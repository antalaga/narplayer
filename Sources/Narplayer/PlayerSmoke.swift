import AppKit
import NarplayerCore

/// A self-test for the player: --player-smoke OUT FILE...
/// It walks the items with →, ← and checks that each opens in the right view and plays.
@MainActor enum PlayerProbe {
    static let active=CommandLine.arguments.contains("--player-smoke")
    static weak var model:PlayerModel?
    /// How many glows a video has had in full screen.
    static var videoGlows=0
    static func run(output:URL) async {
        var log:[String]=[]
        func sleep(_ s:Double) async { try? await Task.sleep(nanoseconds:UInt64(s*1_000_000_000)) }
        for _ in 0..<100 { if model != nil { break };await sleep(0.1) }
        guard let model else { try? Data("no player".utf8).write(to:output);NSApp.terminate(nil);return }
        // The test changes the owner's player settings; it puts them back at the end.
        let saved=(UserDefaults.standard.object(forKey:"playerVisual"),UserDefaults.standard.object(forKey:"playerFilter"),UserDefaults.standard.object(forKey:"playerShuffle"),UserDefaults.standard.object(forKey:"playerVolume"),UserDefaults.standard.object(forKey:"playerMuted"),UserDefaults.standard.object(forKey:"playerColours"))
        func state() async -> String {
            for _ in 0..<150 { if !model.preparing,(model.image != nil || model.player != nil || model.failure != nil) { break };await sleep(0.1) }
            await sleep(1.2)
            let kind=model.item?.kind.rawValue ?? "none"
            let shown=model.image != nil ? "image":model.player != nil ? "player":"nothing"
            let moving=model.player.map { $0.rate != 0 && model.clock.time>0.2 } ?? false
            return "\(model.counter) kind=\(kind) shown=\(shown) playing=\(moving) failure=\(model.failure ?? "-")"
        }
        log.append("start  "+(await state()))
        log.append("open   "+OpenTiming.summary)
        // The frame: the window, the stage under the strip, and a picture of the whole window with its colour.
        if let window=NSApp.windows.first(where:{ $0 is PlayerWindow }) {
            let size={ (s:CGSize) in "\(Int(s.width))x\(Int(s.height))" }
            log.append("frame  window=\(size(window.frame.size)) stage=\(size(model.stageFrame.size)) strip=\(Int(PlayerWindow.stripHeight)) look=\(window.effectiveAppearance.name.rawValue)")
            if let view=window.contentView?.superview,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("frame.png"))
            }
            // The same with the playlist open, and the full-screen glow in the room beside the photo.
            model.listShown=true;model.fullScreen=true;await sleep(1.5)
            // A video's glow must follow it without a frame reader on the playing item: one changes how HDR shows.
            if model.item?.kind == .video {
                await sleep(3.5)
                log.append("glow   readers=\(model.player?.currentItem?.outputs.count ?? -1) glows=\(PlayerProbe.videoGlows) playing=\(model.player.map { $0.rate != 0 } ?? false)")
            }
            if let view=window.contentView?.superview,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("list.png"))
            }
            model.listShown=false;model.fullScreen=false;await sleep(0.4)
            // Settings in their panel on the right side of the window.
            model.settingsShown=true;await sleep(0.6)
            if let view=window.contentView?.superview,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("settings.png"))
            }
            log.append("settings shown=\(model.settingsShown) list=\(model.listShown)")
            model.settingsShown=false;await sleep(0.3)
        }
        for _ in 0..<3 { model.next();log.append("→      "+(await state())) }
        model.previous();log.append("←      "+(await state()))
        model.shuffle=true;model.next();log.append("shuffle→ "+(await state()))
        model.previous();log.append("shuffle← "+(await state()))
        model.shuffle=false
        // ↑ ↑ ↓: the jump grows, then starts again at 5 s when the direction changes.
        let before=model.clock.time
        model.jump(forward:true);let first=model.jumpNote ?? "-"
        model.jump(forward:true);let second=model.jumpNote ?? "-"
        model.jump(forward:false);let back=model.jumpNote ?? "-"
        let requested=model.clock.time
        await sleep(0.5)
        log.append("jumps  \(first) \(second) \(back) time \(Int(before))→requested \(Int(requested))→\(Int(model.clock.time))")
        // A click cycles the song views: picture, five waves, black, and back to the start.
        let start=model.visual;var seen:[Int]=[]
        for _ in 0..<PlayerModel.visuals { model.nextVisual();seen.append(model.visual);await sleep(0.2) }
        log.append("views  \(start) → \(seen.map(String.init).joined(separator:",")) peaks=\(model.peaks.count)")
        for filter in PlayFilter.allCases { model.filter=filter;log.append("filter \(filter.rawValue) "+(await state())) }
        model.filter = .all
        log.append("choices "+model.navigator.filters.map(\.rawValue).joined(separator:","))
        for query in ["tone","SAMPLE","clip mkv","nothing-like-this"] {
            model.search=query;log.append("search \(query) → \(model.listed.map { model.navigator.items[$0].url.lastPathComponent })")
        }
        model.search=""
        // Volume reaches the player; Add keeps the current item; removing the current item moves on.
        model.volume=0.4;model.muted=true
        log.append("volume \(model.player?.volume ?? -1) muted=\(model.player?.isMuted ?? false)")
        model.muted=false
        let playing=model.item?.url.lastPathComponent ?? "-",count=model.navigator.items.count
        if let first=model.navigator.items.first?.url { await model.addAsync([first]) }
        log.append("add same file → \(model.navigator.items.count-count) new")
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-smoke-\(UUID().uuidString)",isDirectory:true)
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let copy=folder.appendingPathComponent("added copy.\(model.navigator.items[0].url.pathExtension)")
        try? FileManager.default.copyItem(at:model.navigator.items[0].url,to:copy)
        await model.addAsync([copy])
        log.append("add new file → \(model.navigator.items.count) items, still \(model.item?.url.lastPathComponent ?? "-") (was \(playing))")
        if let current=model.navigator.current { model.remove([current]) }
        log.append("remove current → "+(await state()))
        model.listShown=true
        model.readInfo()
        for _ in 0..<50 { if model.info.count >= model.navigator.items.count { break };await sleep(0.1) }
        log.append("details "+model.details(0).replacingOccurrences(of:"\n",with:" | "))
        model.listShown=false
        try? FileManager.default.removeItem(at:folder)
        // Zoom: the layer of the photo (and the video) really scales, panning stays inside the edges, and 0 resets.
        func views(_ view:NSView)->[NSView] { [view]+view.subviews.flatMap(views) }
        if let window=NSApp.windows.first(where:{ $0.isVisible && $0 is PlayerWindow }) {
            for kind in [PlayItem.Kind.photo,.video] {
                guard let index=model.navigator.items.firstIndex(where:{ $0.kind == kind }) else { continue }
                model.jump(to:index);_=await state()
                model.zoomStep(2);await sleep(0.5)
                let modelScale=model.zoom.scale
                let layerScale=views(window.contentView!).compactMap { view -> CGFloat? in
                    guard let layer=view.layer,view is AnimatedImageView.Container || view is VideoLayerView.LayerView else { return nil }
                    return layer.sublayerTransform.m11
                }.first ?? 0
                model.pan(by:CGSize(width:10_000,height:-10_000))
                let limit=(model.zoom.scale-1)*model.stageFrame.width/2
                let inside=abs(model.zoom.offset.width-limit)<0.5
                if kind == .photo,let view=window.contentView,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                    view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("zoom.png"))
                }
                model.resetZoom(animated:false);await sleep(0.3)
                log.append("zoom \(kind.rawValue) → model \(String(format:"%.2f",modelScale)) layer \(String(format:"%.2f",layerScale)) pan-limited=\(inside) reset=\(model.zoom.scale == 1 && model.zoom.offset == .zero)")
            }
        }
        // Menu keys: ⌘↓ ⌘↑ change the volume, ⌃⌘S shows the list, ⌘F puts the cursor in the search field,
        // and there ⌘⌫ deletes the text instead of moving the file to the Trash.
        if let window=NSApp.windows.first(where:{ $0.isVisible && $0 is PlayerWindow }),let menu=NSApp.mainMenu,
           let index=model.navigator.items.firstIndex(where:{ $0.kind != .photo }) {
            model.jump(to:index);_=await state()
            NSApp.activate(ignoringOtherApps:true)
            window.makeKeyAndOrderFront(nil);window.makeFirstResponder(nil);model.listShown=false
            for _ in 0..<30 { if NSApp.keyWindow === window { break };await sleep(0.1) }
            func key(_ key:Int,_ flags:NSEvent.ModifierFlags,code:UInt16)->NSEvent? {
                let text=String(Character(UnicodeScalar(UInt16(key))!))
                let arrow=key >= NSUpArrowFunctionKey && key <= NSRightArrowFunctionKey
                return NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:arrow ? flags.union([.function,.numericPad]):flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)
            }
            // Through the event queue, as a real key press: the key monitor first, then the menu.
            func press(_ k:Int,_ flags:NSEvent.ModifierFlags,code:UInt16) async { if let event=key(k,flags,code:code) { NSApp.postEvent(event,atStart:false) };await sleep(0.3) }
            let volume=model.volume
            await press(NSDownArrowFunctionKey,.command,code:125);let down=model.volume
            await press(NSUpArrowFunctionKey,.command,code:126);let up=model.volume
            await press(Int(Character("s").asciiValue!),[.command,.control],code:1);let listOpen=model.listShown
            await press(Int(Character("f").asciiValue!),.command,code:3);await sleep(0.5)
            let typing=window.firstResponder is NSTextView
            (window.firstResponder as? NSTextView)?.insertText("abc",replacementRange:NSRange(location:NSNotFound,length:0));await sleep(0.2)
            let typed=model.search,count=model.navigator.items.count
            await press(127,.command,code:51)
            let menuReady=menu.items.map(\.title).joined(separator:",")
            log.append("keys   volume \(String(format:"%.1f",volume))→\(String(format:"%.1f",down))→\(String(format:"%.1f",up)) list=\(listOpen) search-focused=\(typing) typed=\(typed) after-⌘⌫=\"\(model.search)\" items \(count)→\(model.navigator.items.count) menus=\(menuReady)")
            model.volume=volume;model.search="";window.makeFirstResponder(nil);model.listShown=false
        }
        // The beat views: the song's beats are found, and each view draws (a picture of each, from 60 s in).
        if let window=NSApp.windows.first(where:{ $0.isVisible && $0 is PlayerWindow }),let index=model.navigator.items.firstIndex(where:{ $0.kind == .audio }) {
            model.jump(to:index);_=await state()
            for _ in 0..<100 { if !model.rhythm.energy.isEmpty { break };await sleep(0.1) }
            if model.duration>70 { model.seek(60);await sleep(0.8) }
            let seconds=model.duration>0 ? model.duration:1
            log.append("rhythm steps=\(model.rhythm.energy.count) beats=\(model.rhythm.beats.count) (\(String(format:"%.1f",Double(model.rhythm.beats.count)/seconds*60)) a minute)")
            model.colours = .soft
            for visual in 1...8 {
                model.visual=visual;await sleep(0.6)
                if let view=window.contentView,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                    view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("visual\(visual).png"))
                }
            }
            // The other colour moods, on the first view.
            for mood in [SongColours.night,.bright] {
                model.colours=mood
                for visual in [1,4,8] {
                    model.visual=visual;await sleep(0.6)
                    if let view=window.contentView,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                        view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("colours-\(mood.name)\(visual).png"))
                    }
                }
            }
            model.colours = .soft
        }
        // Past 100 %, the boost tap runs on the song (muted, so the test is silent).
        if let index=model.navigator.items.firstIndex(where:{ $0.kind == .audio }) {
            model.jump(to:index);_=await state()
            let before=(model.volume,model.muted)
            model.muted=true;model.volume=1.5;await sleep(1)
            let first=model.boostedFrames;await sleep(0.5)
            log.append("boost 150 % → tap running=\(model.boostedFrames>first) player volume=\(model.player?.volume ?? -1)")
            model.volume=before.0;model.muted=before.1
        }
        // Minimized, the player keeps playing.
        if let window=NSApp.windows.first(where:{ $0.isVisible && $0 is PlayerWindow }) {
            model.jump(to:model.navigator.items.firstIndex { $0.kind == .video } ?? 0)
            _=await state()
            // A picture of the window while the video plays, with the time row shown.
            if let view=window.contentView,let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture);try? picture.representation(using:.png,properties:[:])?.write(to:output.appendingPathExtension("png"))
            }
            window.miniaturize(nil);await sleep(1.5)
            let moving=model.player.map { $0.rate != 0 } ?? false
            log.append("minimized → dock=\(NSApp.activationPolicy() == .regular ? "shown":"hidden") playing=\(moving)")
            window.deminiaturize(nil);await sleep(1)
        } else { log.append("minimized → no player window") }
        for (key,value) in [("playerVisual",saved.0),("playerFilter",saved.1),("playerShuffle",saved.2),("playerVolume",saved.3),("playerMuted",saved.4),("playerColours",saved.5)] {
            if let value { UserDefaults.standard.set(value,forKey:key) } else { UserDefaults.standard.removeObject(forKey:key) }
        }
        try? Data(log.joined(separator:"\n").utf8).write(to:output)
        NSApp.terminate(nil)
    }
}
