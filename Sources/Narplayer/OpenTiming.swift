import Foundation
import Darwin

/// Times the first open, from the start of the process. On only with NARPLAYER_TIMING=1 (stderr) and in the self-test.
enum OpenTiming {
    static let on=ProcessInfo.processInfo.environment["NARPLAYER_TIMING"] == "1"
    /// When the process started (wall clock), read from the kernel.
    static let processStart:Double={
        var info=kinfo_proc(),size=MemoryLayout<kinfo_proc>.stride
        var name:[Int32]=[CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()]
        guard sysctl(&name,4,&info,&size,nil,0) == 0 else { return Date().timeIntervalSince1970 }
        let start=info.kp_proc.p_un.__p_starttime
        return Double(start.tv_sec)+Double(start.tv_usec)/1_000_000
    }()
    nonisolated(unsafe) private(set) static var marks:[(String,Int)]=[]
    nonisolated(unsafe) private static var seen=Set<String>()
    /// Notes the first time a step is reached, in milliseconds since the process started.
    static func mark(_ step:String) {
        guard !seen.contains(step) else { return }
        seen.insert(step)
        let ms=Int(((Date().timeIntervalSince1970-processStart)*1000).rounded())
        marks.append((step,ms))
        if on { FileHandle.standardError.write(Data("narplayer-timing \(step) \(ms) ms\n".utf8)) }
    }
    static var summary:String { marks.map { "\($0.0)=\($0.1)" }.joined(separator:" ") }
}
