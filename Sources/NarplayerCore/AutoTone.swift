import Foundation

/// Finds the light, contrast and colour that a picture lacks. A picture that is already good hardly changes.
/// Colours are red, green and blue from 0 to 1, as the screen shows them.
public struct AutoTone:Equatable,Sendable {
    public var gain=SIMD3<Double>(repeating:1)
    public var black=0.0,white=1.0
    public var gamma=1.0
    public var contrast=0.0
    public var colour=1.0
    public init() {}
    private static let weight=SIMD3<Double>(0.2126,0.7152,0.0722)
    private static func light(_ c:SIMD3<Double>)->Double { let w=c*weight;return w.x+w.y+w.z }

    public init(samples:[SIMD3<Float>]) {
        guard samples.count>50 else { return }
        var colours=samples.map { SIMD3<Double>($0) }
        // 1. The darkest part becomes black and the lightest becomes white.
        let raw=colours.map(Self.light).sorted()
        // The light end by the strongest colour: a bright red flower is not a dark part.
        let tops=colours.map { $0.max() }.sorted()
        let low=raw[Int(0.005*Double(raw.count))],high=tops[min(tops.count-1,Int(0.995*Double(tops.count)))]
        guard raw[min(raw.count-1,Int(0.995*Double(raw.count)))]-low>0.04 else { return } // One flat colour: nothing to correct.
        black=min(0.35,low*0.92);white=min(1,max(high*1.01,black+0.25))
        let b=black,w=white
        colours=colours.map { (($0-b)/(w-b)).clamped(lowerBound:SIMD3(repeating:0),upperBound:SIMD3(repeating:1)) }
        // 2. A colour cast: parts that are nearly grey should be grey. Only with enough of such parts, and only
        // part of the way, so the warm light of an evening stays.
        let greys=colours.filter { let l=Self.light($0);return l>0.15 && l<0.95 && $0.max()-$0.min()<0.34*$0.max() }
        if greys.count*3>colours.count {
            let mean=greys.reduce(SIMD3<Double>(repeating:0),+)/Double(greys.count)
            let full=SIMD3<Double>(repeating:Self.light(mean))/mean
            gain=(SIMD3<Double>(repeating:1)+(full-1)*0.5).clamped(lowerBound:SIMD3(repeating:0.88),upperBound:SIMD3(repeating:1.14))
            let shift=gain
            colours=colours.map { $0*shift }
        }
        // 3. The middle tones move part of the way to where a well lit picture has them. A night stays a night.
        let sorted=colours.map { min(1,Self.light($0)) }.sorted()
        func part(_ p:Double)->Double { sorted[min(sorted.count-1,Int(p*Double(sorted.count)))] }
        let middle=(part(0.35)+part(0.5)+part(0.65))/3
        let wanted=middle<0.4 ? middle+(0.4-middle)*0.4:middle>0.6 ? middle-(middle-0.6)*0.5:middle
        if middle>0.004,middle<0.98 { gamma=min(1.5,max(0.55,log(wanted)/log(middle))) }
        let g=gamma
        // 4. Flat pictures get more contrast, pale ones more colour.
        let done=sorted.map { pow($0,g) },mean=done.reduce(0,+)/Double(done.count)
        let spread=(done.reduce(0) { $0+($1-mean)*($1-mean) }/Double(done.count)).squareRoot()
        contrast=min(0.35,max(0,(0.18-spread)*3))
        let strength=colours.reduce(0.0) { $0+($1.max()-$1.min()) }/Double(colours.count)
        if strength>0.025 { colour=1+min(0.18,max(0,(0.16-strength)*1.6)) }
    }
    public func apply(_ c:SIMD3<Double>)->SIMD3<Double> {
        func tone(_ x:Double)->Double {
            let y=pow(min(1,max(0,x)),gamma)
            return y+(y*y*(3-2*y)-y)*contrast
        }
        let g=((c-black)/(white-black))*gain
        let t=SIMD3(tone(g.x),tone(g.y),tone(g.z))
        let l=Self.light(t)
        return (SIMD3(repeating:l)+(t-l)*colour).clamped(lowerBound:SIMD3(repeating:0),upperBound:SIMD3(repeating:1))
    }
}
