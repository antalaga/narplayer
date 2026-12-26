import CoreGraphics
import Foundation

/// Finds how far a picture leans, from its long straight lines: a horizon, a wall, the edge of a printed photo.
public enum Straighten {
    /// The most it corrects, in degrees. A line that leans more is probably meant to.
    public static let most=12.0
    /// Degrees to turn the picture clockwise so its lines stand straight, or nil when nothing clear leans.
    /// `grey` holds one brightness per pixel, row by row from the top.
    public static func angle(grey:[UInt8],width:Int,height:Int)->Double? {
        guard width>32,height>32,grey.count >= width*height else { return nil }
        let step=0.25,half=Int(most/step),angles=(-half...half).map { Double($0)*step }
        let waves=angles.map { (cos($0 * .pi/180),sin($0 * .pi/180)) }
        let reach=width+height,offset=height
        // Votes for lines at each angle: level ones and upright ones.
        var level=[Float](repeating:0,count:angles.count*reach*2),upright=level
        let edge=max(3,min(width,height)/50) // The picture's own border is always straight, so it does not count.
        for y in edge..<(height-edge) { for x in edge..<(width-edge) {
            let i=y*width+x
            func at(_ dx:Int,_ dy:Int)->Double { Double(grey[i+dy*width+dx]) }
            let gx=at(1,-1)+2*at(1,0)+at(1,1)-at(-1,-1)-2*at(-1,0)-at(-1,1)
            let gy=at(-1,1)+2*at(0,1)+at(1,1)-at(-1,-1)-2*at(0,-1)-at(1,-1)
            let strength=(gx*gx+gy*gy).squareRoot()
            guard strength>60 else { continue }
            let isLevel=abs(gy)>abs(gx)
            // How far the line through this pixel leans, clockwise.
            let lean=(isLevel ? atan(-gx/gy):atan(gy/gx))*180 / .pi
            guard abs(lean) <= most+2 else { continue }
            // Strong edges do not outvote long ones.
            let vote=Float(min(strength,240)/240)
            let first=max(0,Int(((lean-2)/step).rounded())+half),last=min(angles.count-1,Int(((lean+2)/step).rounded())+half)
            guard first <= last else { continue }
            for a in first...last {
                let (c,s)=waves[a]
                let place=isLevel ? Double(y)*c-Double(x)*s:Double(x)*c+Double(y)*s
                let bin=Int(place.rounded())+offset
                guard bin >= 0,bin<reach*2 else { continue }
                if isLevel { level[a*reach*2+bin]+=vote } else { upright[a*reach*2+bin]+=vote }
            }
        } }
        // A line counts by its length squared, and only when it is long enough to be a real line.
        func score(_ votes:[Float],_ long:Int)->[Double] {
            angles.indices.map { a in
                votes[(a*reach*2)..<((a+1)*reach*2)].reduce(0.0) { let part=Double($1)/Double(long);return part>0.12 ? $0+part*part:$0 }
            }
        }
        let across=score(level,width),down=score(upright,height)
        // Level lines say more: upright ones lean with the camera's tilt.
        let total=zip(across,down).map { $0*1.5+$1 }
        guard let best=total.indices.max(by:{ total[$0]<total[$1] }),total[best]>0.03 else { return nil }
        // Between two steps, the neighbours show where the top is.
        var found=angles[best]
        if best>0,best<total.count-1 {
            let a=total[best-1],b=total[best],c=total[best+1],bend=a-2*b+c
            if bend<0 { found+=step*0.5*(a-c)/bend }
        }
        return abs(found)<0.3 || abs(found)>most-0.5 ? nil:-found
    }
    /// How much larger a leaning picture must be to fill its own frame, with no empty corners.
    public static func cover(_ size:CGSize,degrees:Double)->CGFloat {
        guard size.width>0,size.height>0 else { return 1 }
        let c=abs(cos(degrees * .pi/180)),s=abs(sin(degrees * .pi/180))
        return max(c+s*size.height/size.width,c+s*size.width/size.height)
    }
}
