import CoreGraphics
import Foundation

/// Finds how far the camera leaned, from the long straight lines in a picture and from the people in it.
///
/// One line alone can mislead: a ceiling seen from the side slopes, though the camera was straight. In such a view the
/// slope of level lines changes evenly from top to bottom, and the lean of upright lines from left to right. So all the
/// lines are fitted together with that change, and what stays is the camera's own lean. People count as well: over a
/// few of them who agree, the eyes are level and the bodies upright.
public enum Straighten {
    /// The most it corrects, in degrees. A picture that leans more is probably meant to.
    public static let most=12.0
    /// A straight line, or a person. `lean` is in degrees clockwise; `place` is -1 to 1 across the picture.
    struct Clue { enum Kind { case level,upright,person };let kind:Kind;let lean,place,spread:Double }

    /// Degrees to turn the picture clockwise so it stands straight, or nil when nothing clear leans.
    /// `grey` holds one brightness per pixel, row by row from the top. `people` holds how far each person leans.
    public static func angle(grey:[UInt8],width:Int,height:Int,people:[Double]=[])->Double? {
        angle(lines(grey:grey,width:width,height:height)+clues(people))
    }
    /// All the people together are one clue, at their middle lean. The more they agree, the more it counts: when each one
    /// leans another way it says almost nothing. One person alone may just tilt the head.
    static func clues(_ people:[Double])->[Clue] {
        func middle(_ v:[Double])->Double { let v=v.sorted();return (v[(v.count-1)/2]+v[v.count/2])/2 }
        let near=people.filter { abs($0)<25 }
        guard !near.isEmpty else { return [] }
        let lean=middle(near),apart=1.48*middle(near.map { abs($0-lean) })
        let spread=near.count == 1 ? 6:max(1.2,((16+4*apart*apart)/Double(near.count)).squareRoot())
        return [Clue(kind:.person,lean:lean,place:0,spread:spread)]
    }
    static func angle(_ clues:[Clue])->Double? {
        guard !clues.isEmpty else { return nil }
        // How badly a lean explains the clues. A clue that does not fit at all counts only a little more than one that fits badly.
        func cost(_ roll:Double)->Double {
            var change=(level:0.0,upright:0.0)
            var total=0.0
            for _ in 0..<8 {
                var a=(0.0,0.0),b=(0.0,0.0) // Weighted sums for the change of the level lines and of the upright ones.
                total=0
                for clue in clues {
                    let k=clue.kind == .level ? change.level:clue.kind == .upright ? change.upright:0
                    let miss=(clue.lean-roll-k*clue.place)/clue.spread,weight=1/(1+miss*miss/4)/(clue.spread*clue.spread)
                    total+=4*log(1+miss*miss/4)
                    let x=weight*clue.place*clue.place,y=weight*clue.place*(clue.lean-roll)
                    if clue.kind == .level { a.0+=x;b.0+=y } else if clue.kind == .upright { a.1+=x;b.1+=y }
                }
                total+=(change.level*change.level+change.upright*change.upright)/(slant*slant)
                change=(b.0/(a.0+1/(slant*slant)),b.1/(a.1+1/(slant*slant)))
            }
            // Most pictures lean only a little.
            return total+roll*roll/60
        }
        let step=0.25,half=Int(most/step),costs=(-half...half).map { cost(Double($0)*step) }
        let best=costs.indices.min { costs[$0]<costs[$1] }!
        // Straight explains the picture about as well: leave it.
        guard costs[half]-costs[best]>1.5 else { return nil }
        var roll=Double(best-half)*step
        if best>0,best<costs.count-1 {
            let a=costs[best-1],b=costs[best],c=costs[best+1],bend=a-2*b+c
            if bend>0 { roll+=step*0.5*(a-c)/bend }
        }
        return abs(roll)<0.3 || abs(roll)>most-0.5 ? nil:-roll
    }
    /// How much a view from the side usually changes the lean between the middle and the edge, in degrees.
    private static let slant=4.0

    /// The long straight lines that are nearly level or nearly upright.
    static func lines(grey:[UInt8],width:Int,height:Int)->[Clue] {
        guard width>32,height>32,grey.count >= width*height else { return [] }
        let step=0.25,reachAngle=most+8,half=Int(reachAngle/step),angles=(-half...half).map { Double($0)*step }
        let waves=angles.map { (cos($0 * .pi/180),sin($0 * .pi/180)) }
        let span=(width+height)*2,offset=height
        // A little softer first: a sharp slanted edge is a staircase, and each step would look level.
        var soft=grey[0..<(width*height)].map(Float.init)
        for _ in 0..<2 {
            let from=soft
            for y in 1..<(height-1) { for x in 1..<(width-1) {
                let i=y*width+x
                func row(_ i:Int)->Float { from[i-1]+2*from[i]+from[i+1] }
                soft[i]=(row(i-width)+2*row(i)+row(i+width))/16
            } }
        }
        /// The points on edges, to measure each line again from its own points.
        var points:[(x:Float,y:Float,lean:Float,weight:Float,isLevel:Bool)]=[]
        // Votes for lines at each angle: level ones and upright ones.
        var level=[Float](repeating:0,count:angles.count*span),upright=level
        let edge=max(3,min(width,height)/50) // The picture's own border is always straight, so it does not count.
        for y in edge..<(height-edge) { for x in edge..<(width-edge) {
            let i=y*width+x
            func at(_ dx:Int,_ dy:Int)->Double { Double(soft[i+dy*width+dx]) }
            let gx=at(1,-1)+2*at(1,0)+at(1,1)-at(-1,-1)-2*at(-1,0)-at(-1,1)
            let gy=at(-1,1)+2*at(0,1)+at(1,1)-at(-1,-1)-2*at(0,-1)-at(1,-1)
            let strength=(gx*gx+gy*gy).squareRoot()
            guard strength>24 else { continue }
            let isLevel=abs(gy)>abs(gx)
            // How far the line through this pixel leans, clockwise.
            let lean=(isLevel ? atan(-gx/gy):atan(gy/gx))*180 / .pi
            guard abs(lean) <= reachAngle else { continue }
            // Strong edges do not outvote long ones.
            let vote=Float(min(strength,100)/100)
            points.append((Float(x),Float(y),Float(lean),vote,isLevel))
            let first=max(0,Int(((lean-2)/step).rounded())+half),last=min(angles.count-1,Int(((lean+2)/step).rounded())+half)
            guard first <= last else { continue }
            for a in first...last {
                let (c,s)=waves[a]
                let bin=Int((isLevel ? Double(y)*c-Double(x)*s:Double(x)*c+Double(y)*s).rounded())+offset
                guard bin>0,bin<span-1 else { continue }
                if isLevel { level[a*span+bin]+=vote } else { upright[a*span+bin]+=vote }
            }
        } }
        /// The line through the points close to a first guess: its lean, where it crosses the middle, and how long it is.
        func measure(_ angle:Int,_ crossing:Double,_ kind:Clue.Kind,_ middle:Double,_ across:Int)->(lean:Double,crossing:Double,length:Double)? {
            // Along the line (u, from the middle) and across it (v). An upright line leans clockwise when its top goes right.
            let sign=kind == .level ? 1.0:-1.0
            var slope=tan(angles[angle] * .pi/180)*sign,base=crossing,length=0.0
            for reach in [2.5,1.6] {
                var n=0.0,su=0.0,sv=0.0,suu=0.0,suv=0.0
                let guess=atan(slope*sign)*180 / .pi
                for point in points where point.isLevel == (kind == .level) {
                    let u=Double(kind == .level ? point.x:point.y)-middle,v=Double(kind == .level ? point.y:point.x)
                    guard abs(v-base-slope*u)<reach,abs(Double(point.lean)-guess)<6 else { continue }
                    let w=Double(point.weight);n+=w;su+=w*u;sv+=w*v;suu+=w*u*u;suv+=w*u*v
                }
                let spread=n*suu-su*su
                guard n>8,spread>0 else { return nil }
                slope=(n*suv-su*sv)/spread;base=(sv-slope*su)/n
                // A line with evenly placed points is 3.46 times as long as their standard deviation.
                length=3.46*(spread.squareRoot()/n)
            }
            return (atan(slope*sign)*180 / .pi,base,length)
        }
        /// The longest line first, then the next one at another place.
        func longest(_ votes:[Float],_ kind:Clue.Kind,along:Int,across:Int)->[Clue] {
            var peaks:[(length:Double,angle:Int,bin:Int)]=[]
            for a in angles.indices { for bin in 1..<(span-1) {
                let v=votes[a*span+bin]
                guard Double(v)>0.14*Double(along),v >= votes[a*span+bin-1],v >= votes[a*span+bin+1] else { continue }
                peaks.append((Double(v)/Double(along),a,bin))
            } }
            peaks.sort { $0.length>$1.length }
            var found:[Clue]=[]
            for peak in peaks {
                let (c,s)=waves[peak.angle],middle=Double(along)/2
                // Where the line crosses the middle of the picture.
                let crossing=(Double(peak.bin-offset)+(kind == .level ? s:-s)*middle)/c
                let place=crossing/Double(across)*2-1
                // Lines close together are one thing, such as the two edges of a ceiling.
                guard abs(place)<1.1,!found.contains(where:{ abs($0.place-place)<0.09 }) else { continue }
                guard let line=measure(peak.angle,crossing,kind,middle,across) else { continue }
                let at=line.crossing/Double(across)*2-1
                guard abs(line.lean) <= reachAngle,!found.contains(where:{ abs($0.place-at)<0.09 }) else { continue }
                found.append(Clue(kind:kind,lean:line.lean,place:at,spread:min(2.5,max(kind == .level ? 0.5:1.4,0.35*Double(along)/line.length))))
                if found.count == 14 { break }
            }
            return found
        }
        return longest(level,.level,along:width,across:height)+longest(upright,.upright,along:height,across:width)
    }
    /// How much larger a leaning picture must be to fill its own frame, with no empty corners.
    public static func cover(_ size:CGSize,degrees:Double)->CGFloat {
        guard size.width>0,size.height>0 else { return 1 }
        let c=abs(cos(degrees * .pi/180)),s=abs(sin(degrees * .pi/180))
        return max(c+s*size.height/size.width,c+s*size.width/size.height)
    }
}
