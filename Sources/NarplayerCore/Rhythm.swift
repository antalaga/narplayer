import Foundation

/// The song's energy and beats, for the moving song views. Made once per song from the energy of each step.
public struct Rhythm:Sendable,Equatable {
    /// Energy of each step from 0 to 1, scaled so the loudest step is 1.
    public let energy:[Float]
    /// How sudden the rise in energy is at each step, from 0 to 1. High at a drum hit.
    public let onsets:[Float]
    /// The steps where a beat starts, in order.
    public let beats:[Int]
    /// The running total of the energy, scaled so the end is the step count. Motion driven by it
    /// goes fast in loud parts and slow in quiet parts, and never jumps.
    public let travel:[Float]

    public init() { energy=[];onsets=[];beats=[];travel=[] }
    /// `window` is how many earlier steps a step is compared with.
    public init(energy raw:[Float],window:Int=6) {
        let loudest=raw.max() ?? 0
        let energy=loudest>0 ? raw.map { $0/loudest }:raw
        let count=energy.count
        // A rise above the average of the steps just before.
        var rise=[Float](repeating:0,count:count),sum:Float=0
        for i in 0..<count {
            if i>0 { sum+=energy[i-1] }
            if i>window { sum-=energy[i-window-1] }
            let before=i == 0 ? energy[0]:sum/Float(min(i,window))
            rise[i]=max(0,energy[i]-before)
        }
        // Scale by a loud rise of this song (not the single loudest), so most drum hits come near 1.
        let sorted=rise.filter { $0>0 }.sorted()
        let scale=sorted.isEmpty ? 1:max(0.0001,sorted[min(sorted.count-1,Int(Double(sorted.count)*0.95))])
        let onsets=rise.map { min(1,$0/scale) }
        // A beat is a strong rise that is the highest of its neighbours.
        var beats:[Int]=[],last = -10
        for i in 0..<count where onsets[i]>0.45 && i-last>2 {
            let low=max(0,i-2),high=min(count-1,i+2)
            if onsets[low...high].max() == onsets[i] { beats.append(i);last=i }
        }
        var travel=[Float](repeating:0,count:count),total:Float=0
        for i in 0..<count { total+=energy[i];travel[i]=total }
        if total>0 { let k=Float(count)/total;travel=travel.map { $0*k } }
        self.energy=energy;self.onsets=onsets;self.beats=beats;self.travel=travel
    }
    /// How many beats there are up to and including `step`.
    public func beatCount(upTo step:Int)->Int {
        // The first beat after `step`, by halving.
        var low=0,high=beats.count
        while low<high { let mid=(low+high)/2;if beats[mid] <= step { low=mid+1 } else { high=mid } }
        return low
    }
    /// The beats in the `span` steps up to and including `step`, newest first.
    public func beats(before step:Int,span:Int)->[Int] {
        var found:[Int]=[],i=beatCount(upTo:step)-1
        while i >= 0,beats[i]>step-span { found.append(beats[i]);i-=1 }
        return found
    }
}
