#!/usr/bin/env swift
// Draws the Narplayer icon from its SVG files and writes Resources/NarplayerIcon.icns and
// Resources/NarplayerIcon.png. The smallest sizes use a simpler drawing, because the seeds blur there.
// Run from the repository root: swift scripts/make-icon.swift
// Any other SVG: swift scripts/make-icon.swift Resources/NarplayerMark.svg OUT.png WIDTH
import AppKit
import WebKit

/// One picture of an SVG file, with a clear background, `width` points wide.
@MainActor func render(_ file:URL,width:CGFloat) async throws->NSImage {
    let svg=try String(contentsOf:file,encoding:.utf8)
    let box=svg.range(of:#"viewBox="[^"]+""#,options:.regularExpression).map { svg[$0].dropFirst(9).dropLast().split(separator:" ").compactMap { Double($0) } }!
    let size=CGSize(width:width,height:width*box[3]/box[2])
    let view=WKWebView(frame:CGRect(origin:.zero,size:size))
    view.setValue(false,forKey:"drawsBackground")
    view.loadHTMLString("<style>body{margin:0}svg{display:block;width:100vw;height:auto}</style>"+svg,baseURL:nil)
    repeat { try await Task.sleep(nanoseconds:200_000_000) } while view.isLoading
    try await Task.sleep(nanoseconds:500_000_000)
    let whole=WKSnapshotConfiguration();whole.rect=CGRect(origin:.zero,size:size)
    return try await view.takeSnapshot(configuration:whole)
}

/// The picture as a PNG with exactly this many pixels.
func png(_ image:NSImage,_ width:Int)->Data {
    let height=Int((CGFloat(width)*image.size.height/image.size.width).rounded())
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!.retagging(with:.sRGB)!
    NSGraphicsContext.saveGraphicsState()
    let context=NSGraphicsContext(bitmapImageRep:rep)!;context.imageInterpolation = .high
    NSGraphicsContext.current=context
    image.draw(in:NSRect(x:0,y:0,width:width,height:height),from:.zero,operation:.copy,fraction:1)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}

@MainActor func run() async throws {
    let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath),resources=root.appendingPathComponent("Resources")
    let arguments=CommandLine.arguments
    if arguments.count == 4,let width=Int(arguments[3]) {
        try png(try await render(URL(fileURLWithPath:arguments[1]),width:1024),width).write(to:URL(fileURLWithPath:arguments[2]))
        return
    }
    let large=try await render(resources.appendingPathComponent("NarplayerIcon.svg"),width:1024)
    let small=try await render(resources.appendingPathComponent("NarplayerIconSmall.svg"),width:1024)
    let iconset=FileManager.default.temporaryDirectory.appendingPathComponent("NarplayerIcon.iconset")
    try? FileManager.default.removeItem(at:iconset)
    try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
    for base in [16,32,128,256,512] {
        for scale in [1,2] {
            let name=scale == 1 ? "icon_\(base)x\(base).png":"icon_\(base)x\(base)@2x.png",pixels=base*scale
            try png(pixels>32 ? large:small,pixels).write(to:iconset.appendingPathComponent(name))
        }
    }
    try png(large,1024).write(to:resources.appendingPathComponent("NarplayerIcon.png"))
    let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/bin/iconutil")
    task.arguments=["-c","icns",iconset.path,"-o",resources.appendingPathComponent("NarplayerIcon.icns").path]
    try task.run();task.waitUntilExit()
    try? FileManager.default.removeItem(at:iconset)
    print(task.terminationStatus == 0 ? "Wrote Resources/NarplayerIcon.icns":"iconutil failed")
}

let app=NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    do { try await run();exit(0) } catch { print("Failed: \(error)");exit(1) }
}
app.run()
