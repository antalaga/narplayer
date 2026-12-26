import SwiftUI
import AppKit
import AVFoundation
import NarplayerCore

/// The picture under a sideways swipe: it moves with the fingers and the next one comes in beside it.
/// Only the stage observes this object, so the rest of the window is not drawn again while it moves.
@MainActor final class StageSlide:ObservableObject {
    struct Page {
        let item:PlayItem
        /// The list with this item on screen. With shuffle, it keeps the item that was shown beside the picture.
        let navigator:PlayNavigator
        let look:Look
        var image:NSImage?
    }
    static let gap:CGFloat=24
    @Published var offset:CGFloat=0
    @Published var after:Page?
    @Published var before:Page?
    var active=false
    var travel:CGFloat=0
    /// The side that wins when the glide ends: 1, -1, or 0 to stay.
    var landing=0
    var settling:Task<Void,Never>?
    var id=UUID()
    func page(_ side:Int)->Page? { side>0 ? after:before }
    func reset() {
        settling?.cancel();settling=nil;active=false;travel=0;landing=0;id=UUID()
        guard offset != 0 || after != nil || before != nil else { return }
        var still=Transaction();still.disablesAnimations=true
        withTransaction(still) { offset=0;after=nil;before=nil }
    }
}

struct SlidingStage<Content:View>:View {
    @ObservedObject var slide:StageSlide
    let width:()->CGFloat
    @ViewBuilder let content:Content
    var body:some View {
        ZStack {
            content.offset(x:slide.offset)
            if let page=slide.after { NeighbourPage(page:page).offset(x:slide.offset+width()+StageSlide.gap) }
            if let page=slide.before { NeighbourPage(page:page).offset(x:slide.offset-width()-StageSlide.gap) }
        }
    }
}

private struct NeighbourPage:View {
    let page:StageSlide.Page
    var body:some View {
        if page.item.kind == .audio {
            Color.black.overlay {
                VStack(spacing:10) {
                    Image(systemName:"music.note").font(.system(size:44,weight:.light))
                    Text(verbatim:page.item.url.deletingPathExtension().lastPathComponent).font(.system(size:14,weight:.semibold)).lineLimit(1)
                }.foregroundStyle(.white.opacity(0.6)).padding(30)
            }
        } else if let image=page.image { AnimatedImageView(image:image,look:page.look) }
        else { Color.clear }
    }
}

extension PlayerModel {
    /// The fingers move sideways. The first call prepares the pictures on both sides.
    func slideMove(by dx:CGFloat) {
        guard stageFrame.width>0,item != nil else { return }
        if !slide.active {
            finishSlide() // A quick second swipe: the first one lands at once.
            slide.active=true
            slide.after=slidePage(1);slide.before=slidePage(-1)
        }
        slide.travel+=dx
        // With nothing on that side, the picture gives a little and comes back.
        slide.offset=slide.page(slide.travel<0 ? 1:-1) == nil ? slide.travel*0.2:slide.travel
    }
    /// The fingers left the trackpad.
    func slideEnd(velocity:CGFloat) {
        guard slide.active else { return }
        slide.active=false
        let width=stageFrame.width
        var side=SwipeRelease.step(travel:slide.travel,velocity:velocity,width:width)
        if side != 0,slide.page(side) == nil { side=0 }
        slide.landing=side
        withAnimation(.easeOut(duration:0.22)) { slide.offset = -CGFloat(side)*(width+StageSlide.gap) }
        slide.settling=Task { [weak self] in
            try? await Task.sleep(nanoseconds:230_000_000)
            if !Task.isCancelled { self?.finishSlide() }
        }
    }
    /// The glide is over: the picture beside becomes the picture on screen, in the same place.
    func finishSlide() {
        guard slide.landing != 0,let page=slide.page(slide.landing) else { slide.reset();return }
        let forward=slide.landing>0
        slide.landing=0
        var still=Transaction();still.disablesAnimations=true
        withTransaction(still) { land(page,forward:forward);slide.reset() }
    }
    private func slidePage(_ side:Int)->StageSlide.Page? {
        var ahead=navigator
        guard side>0 ? ahead.next():ahead.previous(),let item=ahead.item else { return nil }
        let id=slide.id,picture=slidePicture(item)
        if picture.image == nil,let work=picture.work {
            Task { [weak self] in
                let box=await work.value
                guard let self,self.slide.id == id,let image=box.image else { return }
                if side>0 { self.slide.after?.image=image } else { self.slide.before?.image=image }
            }
        }
        return StageSlide.Page(item:item,navigator:ahead,look:look(for:item.url),image:picture.image)
    }
}
