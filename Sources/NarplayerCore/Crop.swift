import CoreGraphics

/// The part of a picture that stays after a crop: a rectangle from 0 to 1 on each side, with its origin at the top left.
public enum Crop {
    public static let whole=CGRect(x:0,y:0,width:1,height:1)
    public struct Sides:OptionSet,Hashable,Sendable {
        public let rawValue:Int
        public init(rawValue:Int) { self.rawValue=rawValue }
        public static let left=Sides(rawValue:1),right=Sides(rawValue:2),top=Sides(rawValue:4),bottom=Sides(rawValue:8)
    }
    /// The crop after some of its sides moved. With no sides, the whole crop moves. It stays inside the picture.
    public static func dragged(_ crop:CGRect,_ sides:Sides,by move:CGSize,least:CGSize)->CGRect {
        guard !sides.isEmpty else {
            return CGRect(x:min(1-crop.width,max(0,crop.minX+move.width)),y:min(1-crop.height,max(0,crop.minY+move.height)),width:crop.width,height:crop.height)
        }
        var left=crop.minX,right=crop.maxX,top=crop.minY,bottom=crop.maxY
        let w=min(least.width,crop.width),h=min(least.height,crop.height)
        if sides.contains(.left) { left=min(right-w,max(0,left+move.width)) }
        if sides.contains(.right) { right=max(left+w,min(1,right+move.width)) }
        if sides.contains(.top) { top=min(bottom-h,max(0,top+move.height)) }
        if sides.contains(.bottom) { bottom=max(top+h,min(1,bottom+move.height)) }
        return CGRect(x:left,y:top,width:right-left,height:bottom-top)
    }
    /// The same part of the picture after a quarter turn of the picture.
    public static func turned(_ crop:CGRect,clockwise:Bool)->CGRect {
        clockwise ? CGRect(x:1-crop.maxY,y:crop.minX,width:crop.height,height:crop.width)
                  : CGRect(x:crop.minY,y:1-crop.maxX,width:crop.height,height:crop.width)
    }
    /// The largest rectangle with the shape of `size` in the middle of `bounds`.
    public static func fit(_ size:CGSize,in bounds:CGRect)->CGRect {
        guard size.width>0,size.height>0,bounds.width>0,bounds.height>0 else { return bounds }
        let scale=min(bounds.width/size.width,bounds.height/size.height)
        let w=size.width*scale,h=size.height*scale
        return CGRect(x:bounds.midX-w/2,y:bounds.midY-h/2,width:w,height:h)
    }
    /// Where a cropped picture goes: `clip` is the part in sight, fitted to `bounds`. `picture` is the whole picture
    /// inside the clip. Both have their origin at the bottom left, as AppKit views do.
    public static func place(_ size:CGSize,crop:CGRect,in bounds:CGRect)->(clip:CGRect,picture:CGRect) {
        let clip=fit(CGSize(width:size.width*crop.width,height:size.height*crop.height),in:bounds)
        let w=clip.width/crop.width,h=clip.height/crop.height
        return (clip,CGRect(x:-crop.minX*w,y:-(1-crop.maxY)*h,width:w,height:h))
    }
}
