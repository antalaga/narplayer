import AppKit
import SwiftUI
import Combine
import AVFoundation
import NarplayerCore

/// Narplayer's colour, as chosen in Settings › General. Blue unless another is chosen.
extension NSColor { static var narplayer:NSColor { ThemeColour.current.colour } }
extension Color { static var narplayer:Color { Color(nsColor:.narplayer) } }

/// One player window. Minimized, it keeps playing. Closed, it stops and lets go of its files.
final class PlayerWindow:NSWindow {
    let model:PlayerModel
    var onClose:()->Void={}
    /// The opening zoom, kept until the window shows.
    var opening:Opening?
    private var titleWatch:AnyCancellable?
    static let minimumSize=NSSize(width:640,height:420)
    init(model:PlayerModel,frame:NSRect) {
        self.model=model
        super.init(contentRect:frame,styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        titleVisibility = .hidden;titlebarAppearsTransparent=true;isReleasedWhenClosed=false
        // The window follows the system's look (light or dark, as in System Settings) in a faint tone of the
        // colour chosen in Settings: the frame around the picture, the playlist and the controls.
        backgroundColor=ThemeColour.surface
        collectionBehavior.insert(.fullScreenPrimary);contentMinSize=Self.minimumSize
        let hosting=NSHostingView(rootView:MediaPlayerView(model:model).themed());hosting.sizingOptions=[]
        contentView=hosting
        // The title (for the Window menu and Mission Control) follows the item on screen.
        titleWatch=model.$navigator.map { $0.item?.url }.removeDuplicates().sink { [weak self] url in
            self?.title=url?.lastPathComponent ?? "Narplayer";self?.representedURL=url
        }
        acceptsMouseMovedEvents=true
        model.undoManager=undoManager
        // A new colour in Settings repaints the window at once.
        themeWatch=NotificationCenter.default.addObserver(forName:UserDefaults.didChangeNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,ThemeColour.current != self.theme else { return }
                self.theme=ThemeColour.current
                if self.isOpaque { self.backgroundColor=ThemeColour.surface }
                self.contentView?.superview?.needsDisplay=true
            }
        }
        setButtons(false,animated:false)
        // The model knows when the window is in full screen, for the glow around the picture.
        let changes:[(Notification.Name,Bool)]=[(NSWindow.willEnterFullScreenNotification,true),(NSWindow.didExitFullScreenNotification,false),(NSWindow.didEnterFullScreenNotification,true)]
        for (name,full) in changes {
            fullScreenWatches.append(NotificationCenter.default.addObserver(forName:name,object:self,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.fullScreen=full }
            })
        }
    }
    private var fullScreenWatches:[NSObjectProtocol]=[]
    private var themeWatch:NSObjectProtocol?
    private var theme=ThemeColour.current
    /// The height of the strip under the hidden title bar, above the picture.
    static let stripHeight:CGFloat={
        let content=NSRect(x:0,y:0,width:400,height:400)
        return NSWindow.frameRect(forContentRect:content,styleMask:[.titled]).height-content.height
    }()
    /// The window's colour, for the frame around the picture and for the opening zoom.
    static func stageColour(for appearance:NSAppearance=NSApp.effectiveAppearance)->NSColor {
        var colour=NSColor.black
        appearance.performAsCurrentDrawingAppearance { colour=NSColor(cgColor:ThemeColour.surface.cgColor) ?? .black }
        return colour
    }
    override func close() { buttonsTask?.cancel();themeWatch.map(NotificationCenter.default.removeObserver);themeWatch=nil;fullScreenWatches.forEach { NotificationCenter.default.removeObserver($0) };fullScreenWatches=[];model.close();super.close();onClose();onClose={} }

    // MARK: Almost frameless

    /// The picture fills the window. The close, minimize and zoom buttons show only while the pointer
    /// moves over the window, and fade a moment after it stops (they stay while the pointer is near them).
    private var buttonsTask:Task<Void,Never>?
    private var buttonsShown=true
    private var buttons:[NSButton] { [.closeButton,.miniaturizeButton,.zoomButton].compactMap { standardWindowButton($0) } }
    private func setButtons(_ shown:Bool,animated:Bool=true) {
        guard shown != buttonsShown else { return }
        buttonsShown=shown
        let buttons=self.buttons
        guard animated else { for button in buttons { button.alphaValue=shown ? 1:0 };return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration=shown ? 0.12:0.3
            for button in buttons { button.animator().alphaValue=shown ? 1:0 }
        }
    }
    override func sendEvent(_ event:NSEvent) {
        switch event.type {
        case .mouseMoved,.leftMouseDragged,.mouseEntered: pointerMoved()
        case .mouseExited: if !NSMouseInRect(NSEvent.mouseLocation,frame,false) { buttonsTask?.cancel();setButtons(false) }
        default: break
        }
        super.sendEvent(event)
    }
    private func pointerMoved() {
        setButtons(true)
        buttonsTask?.cancel()
        buttonsTask=Task { [weak self] in
            try? await Task.sleep(nanoseconds:2_000_000_000)
            guard !Task.isCancelled,let self else { return }
            // Near the buttons, they stay.
            let point=NSEvent.mouseLocation
            if NSMouseInRect(point,self.frame,false),point.y>self.frame.maxY-40,point.x<self.frame.minX+100 { return }
            self.setButtons(false)
            // In full screen the resting pointer hides too, but not over the bar or an open panel.
            if self.isKeyWindow,self.styleMask.contains(.fullScreen),!self.model.listShown,!self.model.settingsShown,!self.model.adjustShown,
               point.y>self.frame.minY+MediaPlayerView.barZone { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    // MARK: Menu commands for the item on screen

    var current:Int? { model.navigator.current.flatMap { model.navigator.items.indices.contains($0) ? $0:nil } }
    /// While the search field has the cursor, keys such as ⌘⌫ and ⌘← edit the text, so these commands are off.
    var typing:Bool { firstResponder is NSTextView }
    @objc func showInFinder(_ sender:Any?) { if let current { NSWorkspace.shared.activateFileViewerSelecting([model.navigator.items[current].url]) } }
    @objc func moveToTrash(_ sender:Any?) { if let current { model.moveToTrash(current) } }
    @objc func showInfo(_ sender:Any?) {
        guard let current else { return }
        let entry=model.navigator.items[current]
        Task { [weak self] in
            guard let self else { return }
            if self.model.info[entry.url] == nil {
                let found=await ItemInfo.read(entry)
                self.model.storeInfo(found,for:entry.url)
            }
            guard self.isVisible,let index=self.model.navigator.items.firstIndex(where:{ $0.url == entry.url }) else { return }
            let lines=self.model.details(index).components(separatedBy:"\n")
            let alert=NSAlert();alert.messageText=lines.first ?? "";alert.informativeText=lines.dropFirst().joined(separator:"\n")
            alert.icon=NSWorkspace.shared.icon(forFile:entry.url.path)
            alert.beginSheetModal(for:self) { _ in }
        }
    }
    /// ⌘C comes here first: with the cursor in a photo's text, the menu would find nothing to copy when no text is selected.
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if !typing,model.photoText.selecting,event.modifierFlags.intersection([.command,.shift,.option,.control]) == .command,event.charactersIgnoringModifiers == "c" { copy(nil);return true }
        return super.performKeyEquivalent(with:event)
    }
    /// ⌘C copies the text selected in a photo, or else the file, to paste in Finder, Mail or Messages.
    @objc func copy(_ sender:Any?) {
        guard let current else { return }
        if model.photoText.copySelection() { model.showNote("Text copied");return }
        let pasteboard=NSPasteboard.general;pasteboard.clearContents();pasteboard.writeObjects([model.navigator.items[current].url as NSURL])
        model.showNote("Copied")
    }
    @objc func findInList(_ sender:Any?) { model.searchRequest+=1 }
    @objc func togglePlaylist(_ sender:Any?) { model.listShown.toggle() }
    @objc func toggleSettings(_ sender:Any?) { model.settingsShown.toggle() }
    @objc func zoomInPicture(_ sender:Any?) { model.zoomStep(1) }
    @objc func zoomOutPicture(_ sender:Any?) { model.zoomStep(-1) }
    @objc func wholePicture(_ sender:Any?) { model.resetZoom() }
    @objc func rotateLeft(_ sender:Any?) { model.rotate(clockwise:false) }
    @objc func rotateRight(_ sender:Any?) { model.rotate(clockwise:true) }
    @objc func savePicture(_ sender:Any?) { model.save() }
    @objc func toggleAdjust(_ sender:Any?) { model.adjustShown.toggle() }
    @objc func togglePlayback(_ sender:Any?) { model.togglePlay() }
    @objc func nextItem(_ sender:Any?) { model.next() }
    @objc func previousItem(_ sender:Any?) { model.previous() }
    @objc func volumeUp(_ sender:Any?) { model.changeVolume(by:0.1) }
    @objc func volumeDown(_ sender:Any?) { model.changeVolume(by:-0.1) }
    @objc func toggleMute(_ sender:Any?) { model.toggleMute() }
    @objc func toggleShuffle(_ sender:Any?) { model.shuffle.toggle() }
    @objc func chooseSongColours(_ sender:NSMenuItem) { if let mood=SongColours(rawValue:sender.tag) { model.chooseColours(mood) } }
    override func validateMenuItem(_ item:NSMenuItem)->Bool {
        let kind=current.map { model.navigator.items[$0].kind },count=model.navigator.items.count
        switch item.action {
        case #selector(showInFinder(_:)),#selector(showInfo(_:)),#selector(copy(_:)): return kind != nil
        case #selector(moveToTrash(_:)): return kind != nil && !typing
        case #selector(togglePlaylist(_:)): item.title=model.listShown ? "Hide Playlist":"Show Playlist";return true
        case #selector(zoomInPicture(_:)),#selector(zoomOutPicture(_:)),#selector(wholePicture(_:)),#selector(rotateLeft(_:)),#selector(rotateRight(_:)): return model.canZoom && !typing
        case #selector(savePicture(_:)): return model.canSave
        case #selector(toggleAdjust(_:)): item.title=model.adjustShown ? "Hide Adjust":"Show Adjust";return model.canZoom || model.adjustShown
        case #selector(togglePlayback(_:)): item.title=model.clock.playing ? "Pause":"Play";return kind == .video || kind == .audio
        case #selector(nextItem(_:)),#selector(previousItem(_:)): return count>1 && !typing
        case #selector(volumeUp(_:)),#selector(volumeDown(_:)): return kind != nil && kind != .photo && !typing
        case #selector(toggleMute(_:)): item.state=model.muted ? .on:.off;return kind != nil && kind != .photo && !typing
        case #selector(toggleShuffle(_:)): item.state=model.shuffle ? .on:.off;return count>2
        case #selector(chooseSongColours(_:)): item.state=model.colours.rawValue == item.tag ? .on:.off;return true
        default: return super.validateMenuItem(item)
        }
    }
}

/// Opening with a recent item goes to the player, not to a document.
final class RecentItems:NSDocumentController {
    override func openDocument(withContentsOf url:URL,display:Bool,completionHandler:@escaping (NSDocument?,Bool,Error?)->Void) {
        MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.open([url]) }
        completionHandler(nil,false,nil)
    }
}

@MainActor final class AppDelegate:NSObject,NSApplicationDelegate {
    private var windows:[PlayerWindow]=[]
    private var openedAtLaunch=false
    private var launched=false
    /// Finder can send one selection in several parts, a few milliseconds apart. The first part opens
    /// a window at once; parts that come soon after it join the same window's list.
    private final class Selection {
        var urls:[URL]
        var last=ProcessInfo.processInfo.systemUptime
        var window:PlayerWindow?
        init(_ urls:[URL]) { self.urls=urls }
    }
    private var selection:Selection?
    /// Lists being built. While one is built there is no window yet, but the app must not quit.
    private var opening=0

    func applicationWillFinishLaunching(_ notification:Notification) {
        _=RecentItems() // The first document controller made becomes the shared one.
        NSApp.mainMenu=Menus.make()
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        launched=true;OpenTiming.mark("launched")
        // Self-test for the player: --player-smoke OUT FILE...
        if let index=CommandLine.arguments.firstIndex(of:"--player-smoke"),index+2<CommandLine.arguments.count {
            let output=URL(fileURLWithPath:CommandLine.arguments[index+1])
            open(CommandLine.arguments[(index+2)...].map { URL(fileURLWithPath:$0) },remember:false)
            Task { @MainActor in await PlayerProbe.run(output:output) }
            return
        }
        // Self-test for the Settings window: --settings-shot OUT [--dark]
        if let index=CommandLine.arguments.firstIndex(of:"--settings-shot"),index+1<CommandLine.arguments.count {
            SettingsPages.draw(to:URL(fileURLWithPath:CommandLine.arguments[index+1]),dark:CommandLine.arguments.contains("--dark"));NSApp.terminate(nil);return
        }
        // Wait one turn: files opened from Finder or Nar arrive just after launch.
        DispatchQueue.main.async { [self] in
            DefaultPlayer.offerOnce()
            if !openedAtLaunch && windows.isEmpty && opening == 0 { showOpenPanel() }
        }
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        if !launched { openedAtLaunch=true }
        OpenTiming.mark("files")
        let now=ProcessInfo.processInfo.systemUptime
        if let selection,now-selection.last<0.15 {
            selection.last=now
            selection.urls=Self.ordered(selection.urls+urls)
            for url in urls.prefix(10) { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
            if let window=selection.window { rebuild(window,for:selection) }
            return
        }
        let selection=Selection(Self.ordered(urls))
        self.selection=selection
        open(selection.urls,selection:selection)
    }
    /// A selection in name order, without repeats.
    private static func ordered(_ urls:[URL])->[URL] {
        var seen=Set<URL>()
        return urls.filter { seen.insert($0.standardizedFileURL).inserted }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
    /// A later part of the selection came: the window's list becomes the whole selection.
    private func rebuild(_ window:PlayerWindow,for selection:Selection) {
        let urls=selection.urls
        Task { [weak self,weak window] in
            let built=await Self.items(for:urls)
            guard let self,let window,window.isVisible,self.selection === selection,selection.urls == urls,!built.items.isEmpty else { return }
            window.model.replaceList(built.items)
        }
    }
    /// A click on the Dock icon with no window open asks for files.
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !flag && windows.allSatisfy({ !$0.isMiniaturized }) { showOpenPanel() }
        return true
    }
    /// The Open panel is a window too. When it closes, the player window is not there yet
    /// (the folder scan still runs), so the app must not quit at that moment.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { opening == 0 }

    /// Plays photos, videos and music in a new window. A folder plays the media inside it.
    /// The folder scan runs off the main actor, so a large folder does not freeze the app.
    /// The first picture is read at the same time (see Opening), so the window opens with it.
    func open(_ urls:[URL],remember:Bool=true) { open(urls,remember:remember,selection:nil) }
    private func open(_ urls:[URL],remember:Bool=true,selection:Selection?) {
        guard !urls.isEmpty else { return }
        opening+=1
        let first=Self.firstFile(urls)
        var look=first.flatMap { url in Opening(url,place:{ [weak self] pixels in self?.place(pixels) ?? .zero }) }
        // A selected file is already known. Start it without waiting for folder access or sorting.
        let alone=urls.count == 1 ? first.flatMap { url in PlayItem.Kind.detect(url).map { PlayItem(url:url,kind:$0) } }:nil
        Task { [weak self] in
            guard let self else { return }
            var asked=urls
            let scan=Task { await Self.items(for:urls) }
            let items:[PlayItem],start:Int?
            if let alone {
                items=[alone];start=0
            } else {
                var built=await scan.value
                while let selection,selection.urls != asked { asked=selection.urls;built=await Self.items(for:asked) }
                OpenTiming.mark("list")
                items=built.items;start=built.start
            }
            self.opening-=1
            guard !items.isEmpty else { look?.cancel();self.nothingToPlay(asked);return }
            if remember { for url in asked.prefix(10) { NSDocumentController.shared.noteNewRecentDocumentURL(url) } }
            let model=PlayerModel(items:items,start:start)
            // A folder, or shuffle: the first item is known only now.
            if look?.url != model.item?.url {
                look?.cancel()
                look=model.item.flatMap { item in Opening(item.url,place:{ [weak self] pixels in self?.place(pixels) ?? .zero }) }
            }
            let frame=await look?.placed() ?? self.place(nil)
            if let look,let task=look.picture { model.adoptPicture(task,url:look.url,maxPixel:look.maxPixel) }
            let window=self.present(model,frame:frame,look:look)
            selection?.window=window
            // Finder can deliver more files while we wait for the window's shape.
            if let selection,selection.urls != asked { self.rebuild(window,for:selection);return }
            if let alone {
                let folder=await scan.value
                OpenTiming.mark("list")
                // Preserve edits, and never replace a newer Finder selection with the older scan.
                guard selection == nil || selection?.urls == asked,model.navigator.items == [alone],
                      folder.items.count>1,let index=folder.start else { return }
                var merged=folder.items
                merged[index]=alone
                model.replaceList(merged)
            }
        }
    }
    /// The file the window will most likely show first: the first file chosen (not a folder).
    private static func firstFile(_ urls:[URL])->URL? {
        guard let first=urls.first,(try? first.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) != true else { return nil }
        return first
    }
    /// Builds the playlist in the background. One file opens with the other media in its folder.
    nonisolated static func items(for urls:[URL]) async -> (items:[PlayItem],start:Int?) {
        await Task.detached(priority:.userInitiated) {
            if urls.count == 1,(try? urls[0].resourceValues(forKeys:[.isDirectoryKey]).isDirectory) != true,let around=MediaPlaylist.folder(around:urls[0]) {
                return (around.items,around.start)
            }
            return (MediaPlaylist.items(from:urls),nil)
        }.value
    }
    private func nothingToPlay(_ urls:[URL]) {
        let alert=NSAlert();alert.messageText="There are no photos, videos or music to play here."
        alert.informativeText=urls.map(\.lastPathComponent).prefix(3).joined(separator:", ");alert.runModal()
        if windows.isEmpty && opening == 0 { NSApp.terminate(nil) }
    }
    /// Where a new window goes, with the picture's shape. It steps down and right from the last window,
    /// so it does not hide it exactly; the first one is in the middle of the screen. It stays on the screen.
    private func place(_ pixels:CGSize?)->NSRect {
        let last=windows.last(where:{ $0.isVisible })
        guard let screen=last?.screen ?? NSScreen.main else { return NSRect(x:0,y:0,width:1100,height:760) }
        let visible=screen.visibleFrame.insetBy(dx:16,dy:16)
        let size=Opening.size(for:pixels,in:visible,minimum:PlayerWindow.minimumSize,top:PlayerWindow.stripHeight)
        var frame=NSRect(x:visible.midX-size.width/2,y:visible.midY-size.height/2,width:size.width,height:size.height)
        if let last {
            let topLeft=NSPoint(x:last.frame.minX+28,y:last.frame.maxY-28)
            frame.origin=NSPoint(x:topLeft.x,y:topLeft.y-size.height)
        }
        frame.origin.x=min(max(frame.minX,visible.minX),visible.maxX-frame.width)
        frame.origin.y=min(max(frame.minY,visible.minY),visible.maxY-frame.height)
        return frame.integral
    }
    @discardableResult private func present(_ model:PlayerModel,frame:NSRect,look:Opening?)->PlayerWindow {
        model.plannedSize=frame.size
        model.load(openingAsset:look?.asset)
        let window=PlayerWindow(model:model,frame:frame)
        windows.append(window)
        window.onClose={ [weak self,weak window] in self?.windows.removeAll { $0 === window } }
        if let look { window.animationBehavior = .none;look.attach(window) }
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        OpenTiming.mark("window")
        return window
    }

    // MARK: Menu actions

    @objc func showOpenPanel() {
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
        panel.message="Choose files, a folder or several folders (⌘-click to choose more). A folder plays all its photos, videos and music, also in its subfolders."
        panel.prompt="Play"
        NSApp.activate(ignoringOtherApps:true)
        if panel.runModal() == .OK { open(panel.urls) }
        else if windows.isEmpty && opening == 0 { NSApp.terminate(nil) }
    }
    /// Adds files to the end of the front window's list.
    @objc func addToList() {
        guard let window=NSApp.keyWindow as? PlayerWindow else { showOpenPanel();return }
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
        panel.prompt="Add";panel.message="Choose photos, videos, music or folders to add to the list."
        panel.beginSheetModal(for:window) { response in if response == .OK { MainActor.assumeIsolated { window.model.add(panel.urls) } } }
    }
    @objc func makeDefault() { DefaultPlayer.ask() }
    @objc func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options:[.credits:NSAttributedString(string:"Photos, videos and music, one after another.",attributes:[.font:NSFont.systemFont(ofSize:11),.foregroundColor:NSColor.secondaryLabelColor])])
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc func showShortcuts() {
        let alert=NSAlert();alert.messageText="Narplayer keys"
        alert.informativeText="""
        → or two-finger swipe left: next
        ← or two-finger swipe right: previous
        Scroll up or down (two fingers or the wheel): volume
        Louder than 100 %: at 100 %, push up two more times (up to 200 %)
        Space: play or pause (also the media keys and AirPods)
        ↑ ↓: jump forward or back (press again to jump further)
        F or double-click: full screen
        + − 0: zoom in, out, whole picture (also pinch or ⌘-scroll)
        R and ⇧R: rotate right and left
        A: Adjust (rotate, straighten, auto, crop, save)
        Drag the picture: copy the file to Finder, Mail or Messages
        Click a song, or its side arrows: change the song view
        C: song colours (Soft, Night, Bright)
        Esc: leave full screen, close the volume or the list
        Right-click: commands for the file on screen
        Drop files on the picture: show them now. On the list: add them at the end

        ⌘↑ ⌘↓: volume up or down, ⌥⌘↓: mute
        ⌘⌫: move the file to the Trash, ⌘Z: put it back
        ⌘S: save the changed picture (⌘Z brings the original back)
        ⌘C: copy the file (to paste in Finder, Mail or Messages)
        ⌘I: details of the file
        ⇧⌘R: show the file in Finder
        ⌘F: search the list
        ⌃⌘S: show or hide the list
        ⌃⌘F: full screen
        """
        alert.runModal()
    }
    func validateMenuItem(_ item:NSMenuItem)->Bool {
        if item.action == #selector(addToList) { return NSApp.keyWindow is PlayerWindow }
        return true
    }
}

MainActor.assumeIsolated {
    OpenTiming.mark("main")
    let application=NSApplication.shared
    let delegate=AppDelegate()
    application.delegate=delegate
    application.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { application.run() }
}
