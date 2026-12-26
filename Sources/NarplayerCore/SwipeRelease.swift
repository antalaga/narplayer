import Foundation

/// Decides what a sideways swipe does when the fingers leave the trackpad, as in Photos:
/// a long enough pull or a quick flick turns the page; anything else goes back.
public enum SwipeRelease {
    /// `travel` and `velocity` follow the fingers, right positive (points, and points a second).
    /// Returns 1 for the next item, -1 for the previous one, or 0 to stay.
    public static func step(travel:Double,velocity:Double,width:Double)->Int {
        guard travel.isFinite,velocity.isFinite,width>0,travel != 0 else { return 0 }
        let side=travel<0 ? 1:-1
        // Speed in the direction of the pull; negative when the fingers turned back.
        let speed=travel<0 ? -velocity:velocity
        if speed < -200 { return 0 }
        let far=abs(travel) >= min(160,width*0.2),flick=speed >= 300 && abs(travel) >= 12
        return far || flick ? side:0
    }
}
