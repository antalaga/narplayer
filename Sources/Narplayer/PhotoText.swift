import SwiftUI
import AppKit
import VisionKit
import CoreImage
import NarplayerCore

/// The text in the photo on screen, found by macOS itself (Live Text) on this Mac.
@MainActor final class PhotoText:ObservableObject {
    /// Which picture was read: another file, turn or crop is read again.
    struct Source:Equatable { let url:URL;let version:Int;let shape:Look;let pixels:CGFloat }
    struct Found { let source:Source;let analysis:ImageAnalysis;let size:CGSize }
    @Published private(set) var found:Found?
    /// True while the text can be selected. The symbol on the photo turns it on and off.
    @Published var selecting=false
    fileprivate weak var overlay:ImageAnalysisOverlayView?
    private static let analyzer=ImageAnalyzer()

    /// All the text, line by line, or nil when the photo has none.
    func text(for url:URL?)->String? { found.flatMap { $0.source.url == url ? $0.analysis.transcript:nil } }
    /// Copies the selected text. False when nothing is selected.
    func copySelection()->Bool {
        guard selecting,let overlay,overlay.hasActiveTextSelection else { return false }
        if #available(macOS 14.0,*) { Self.copy(overlay.selectedText);return true }
        let copy=#selector(NSText.copy(_:))
        guard let view=overlay.window?.firstResponder as? NSView,view.isDescendant(of:overlay),view.responds(to:copy) else { return false }
        view.perform(copy,with:nil);return true
    }
    func clear() { found=nil;selecting=false }
    static func copy(_ text:String) { let board=NSPasteboard.general;board.clearContents();board.setString(text,forType:.string) }

    /// Reads the photo after it has been on screen for a moment, so stepping through a folder costs nothing.
    func read(_ image:NSImage?,_ source:Source?) async {
        // The same photo with more pixels (after a zoom) keeps its text until the better one is there.
        let same=found.map { $0.source.url == source?.url && $0.source.version == source?.version && $0.source.shape == source?.shape } ?? false
        if !same { found=nil;selecting=false }
        guard ImageAnalyzer.isSupported,let source,source.url.pathExtension.lowercased() != "gif",
              let picture=image?.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return }
        try? await Task.sleep(nanoseconds:500_000_000)
        guard !Task.isCancelled else { return }
        let shape=source.shape
        let shown=await Task.detached(priority:.utility) { () -> CGImage? in
            guard shape != Look() else { return picture }
            let turned=shape.apply(to:CIImage(cgImage:picture))
            return Colouring.context.createCGImage(turned,from:turned.extent.integral)
        }.value
        guard let shown,!Task.isCancelled,
              let analysis=try? await Self.analyzer.analyze(shown,orientation:.up,configuration:.init(.text)),!Task.isCancelled else { return }
        guard analysis.hasResults(for:.text),!analysis.transcript.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { if !same { found=nil };return }
        // A selection in use is not taken away.
        if same,overlay?.hasActiveTextSelection == true { return }
        found=Found(source:source,analysis:analysis,size:CGSize(width:shown.width,height:shown.height))
    }
}

/// On a photo with text: a small symbol in its corner. A click on it makes the text selectable, like in Photos.
struct PhotoTextLayer:View {
    @ObservedObject var model:PlayerModel
    @ObservedObject var text:PhotoText
    @ObservedObject var slide:StageSlide
    /// The pointer moved a moment ago.
    let pointerActive:Bool
    let onHover:(Bool)->Void
    private var source:PhotoText.Source? {
        guard let item=model.item,item.kind == .photo,!model.cropping,let image=model.image else { return nil }
        return .init(url:item.url,version:model.versions[item.url] ?? 0,shape:model.look.shape,pixels:image.size.width)
    }
    var body:some View {
        GeometryReader { proxy in
            if let found=text.found,let source,found.source.url == source.url,found.source.shape == source.shape,slide.offset == 0 {
                let stage=CGRect(origin:.zero,size:proxy.size),picture=place(found.size,in:stage),seen=picture.intersection(stage)
                if text.selecting {
                    TextOverlay(text:text,analysis:found.analysis).frame(width:picture.width,height:picture.height).position(x:picture.midX,y:picture.midY)
                }
                symbol.position(corner(of:seen,in:stage))
            }
        }
        .clipped()
        .task(id:source) { await text.read(model.image,source) }
        // A song or a video comes next.
        .onDisappear { text.clear() }
    }
    private var symbol:some View {
        let help=text.selecting ? "Done with the text (Esc)":"Select text in the photo"
        return Button { text.selecting.toggle() } label:{
            Image(systemName:"text.viewfinder").font(.system(size:16,weight:.semibold))
                .foregroundStyle(text.selecting ? Color.white:Color.primary.opacity(0.9))
                .frame(width:36,height:36).background(text.selecting ? Color.accentColor:.clear,in:Circle())
                .modifier(PanelSurface(shape:Circle())).contentShape(Circle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help).onHover(perform:onHover)
            .opacity(pointerActive || text.selecting ? 1:0).allowsHitTesting(pointerActive || text.selecting)
            .animation(.easeOut(duration:0.2),value:pointerActive)
    }
    /// Where the photo is on the stage, with its zoom.
    private func place(_ size:CGSize,in stage:CGRect)->CGRect {
        let fit=Crop.fit(size,in:stage),zoom=model.zoom
        return CGRect(x:stage.midX+(fit.minX-stage.midX)*zoom.scale+zoom.offset.width,y:stage.midY+(fit.minY-stage.midY)*zoom.scale+zoom.offset.height,
                      width:fit.width*zoom.scale,height:fit.height*zoom.scale)
    }
    /// The lower right corner of the photo, but never under the control bar.
    private func corner(of seen:CGRect,in stage:CGRect)->CGPoint {
        let x=max(stage.minX+32,seen.maxX-32),bar=min(stage.width-40,680)/2+26
        let low=abs(x-stage.midX)<bar ? stage.maxY-104:stage.maxY-32
        return CGPoint(x:x,y:max(stage.minY+32,min(seen.maxY-32,low)))
    }
}

/// The system's own text selection over the photo.
private struct TextOverlay:NSViewRepresentable {
    let text:PhotoText
    let analysis:ImageAnalysis
    func makeNSView(context:Context)->ImageAnalysisOverlayView {
        let view=ImageAnalysisOverlayView(frame:.zero)
        view.isSupplementaryInterfaceHidden=true;view.preferredInteractionTypes = .textSelection
        view.analysis=analysis;view.selectableItemsHighlighted=true;text.overlay=view;return view
    }
    func updateNSView(_ view:ImageAnalysisOverlayView,context:Context) { if view.analysis !== analysis { view.analysis=analysis;view.selectableItemsHighlighted=true } }
}
