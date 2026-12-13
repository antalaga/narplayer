import AppKit
import SwiftUI
import Combine
import NarplayerCore

/// Narplayer's colour: the red of a pomegranate seed.
extension NSColor { static let narplayer=NSColor(srgbRed:0.89,green:0.16,blue:0.29,alpha:1) }
extension Color { static let narplayer=Color(nsColor:.narplayer) }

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
        // The window follows the system's look (light or dark, as in System Settings): the frame around
        // the picture, the playlist and the controls.
        backgroundColor = .windowBackgroundColor
        collectionBehavior.insert(.fullScreenPrimary);contentMinSize=Self.minimumSize
        model.plannedSize=frame.size
        let hosting=NSHostingView(rootView:MediaPlayerView(model:model).tint(Color.narplayer));hosting.sizingOptions=[]
        contentView=hosting
        // The title (for the Window menu and Mission Control) follows the item on screen.
        titleWatch=model.$navigator.map { $0.item?.url }.removeDuplicates().sink { [weak self] url in
            self?.title=url?.lastPathComponent ?? "Narplayer";self?.representedURL=url
        }
        acceptsMouseMovedEvents=true
        setButtons(false,animated:false)
        // In full screen the window is black and dark, as in Quick Look and Photos.
        for name in [NSWindow.didEnterFullScreenNotification,NSWindow.didExitFullScreenNotification] {
            stageWatches.append(NotificationCenter.default.addObserver(forName:name,object:self,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateStage() }
            })
        }
        updateStage()
    }
    /// The height of the strip under the hidden title bar, above the picture.
    static let stripHeight:CGFloat={
        let content=NSRect(x:0,y:0,width:400,height:400)
        return NSWindow.frameRect(forContentRect:content,styleMask:[.titled]).height-content.height
    }()
    /// The system's window colour, for the frame around the picture and for the opening zoom.
    static func stageColour(for appearance:NSAppearance=NSApp.effectiveAppearance)->NSColor {
        var colour=NSColor.black
        appearance.performAsCurrentDrawingAppearance { colour=NSColor(cgColor:NSColor.windowBackgroundColor.cgColor) ?? .black }
        return colour
    }
    private var stageWatches:[NSObjectProtocol]=[]
    private func updateStage() {
        let full=styleMask.contains(.fullScreen)
        backgroundColor=full ? .black:.windowBackgroundColor
        appearance=full ? NSAppearance(named:.darkAqua):nil
    }
    override func close() { buttonsTask?.cancel();stageWatches.forEach { NotificationCenter.default.removeObserver($0) };stageWatches=[];model.close();super.close();onClose();onClose={} }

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
    /// ⌘C copies the file, to paste in Finder, Mail or Messages.
    @objc func copy(_ sender:Any?) {
        guard let current else { return }
        let pasteboard=NSPasteboard.general;pasteboard.clearContents();pasteboard.writeObjects([model.navigator.items[current].url as NSURL])
        model.showNote("Copied")
    }
    @objc func findInList(_ sender:Any?) { model.searchRequest+=1 }
    @objc func togglePlaylist(_ sender:Any?) { model.listShown.toggle() }
    @objc func zoomInPicture(_ sender:Any?) { model.zoomStep(1) }
    @objc func zoomOutPicture(_ sender:Any?) { model.zoomStep(-1) }
    @objc func wholePicture(_ sender:Any?) { model.resetZoom() }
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
        case #selector(zoomInPicture(_:)),#selector(zoomOutPicture(_:)),#selector(wholePicture(_:)): return model.canZoom && !typing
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
        var look=Self.firstFile(urls).flatMap { url in Opening(url,place:{ [weak self] pixels in self?.place(pixels) ?? .zero }) }
        // One file opens with the media in its folder. Reading a protected folder (Downloads, Desktop,
        // Documents) can wait a second or two for the system's privacy check, so the window does not
        // wait for it: it opens with the file alone, and the folder joins the list when it is read.
        let alone=urls.count == 1 ? look.map { PlayItem(url:$0.url,kind:$0.kind) }:nil
        Task { [weak self] in
            guard let self else { return }
            var asked=urls
            let scan=Task { await Self.items(for:urls) }
            var built=alone == nil ? await scan.value:await Self.wait(scan,seconds:0.1)
            if built != nil {
                // Parts of the selection that came while the list was built.
                while let selection,selection.urls != asked { asked=selection.urls;built=await Self.items(for:asked) }
                OpenTiming.mark("list")
            }
            self.opening-=1
            let items=built?.items ?? alone.map { [$0] } ?? []
            guard !items.isEmpty else { look?.cancel();self.nothingToPlay(asked);return }
            if remember { for url in asked.prefix(10) { NSDocumentController.shared.noteNewRecentDocumentURL(url) } }
            let model=PlayerModel(items:items,start:built == nil ? 0:built?.start)
            // A folder, or shuffle: the first item is known only now.
            if look?.url != model.item?.url {
                look?.cancel()
                look=model.item.flatMap { item in Opening(item.url,place:{ [weak self] pixels in self?.place(pixels) ?? .zero }) }
            }
            let frame=await look?.placed() ?? self.place(nil)
            if let look,let task=look.picture { model.adoptPicture(task,url:look.url,maxPixel:look.maxPixel) }
            let window=self.present(model,frame:frame,look:look)
            selection?.window=window
            if built == nil {
                let folder=await scan.value
                OpenTiming.mark("list")
                if window.isVisible,selection == nil || selection?.urls == asked { window.model.replaceList(folder.items) }
            }
            if let selection,selection.urls != asked { self.rebuild(window,for:selection) }
        }
    }
    /// The task's result, or nil when it takes longer than `seconds`. The task goes on either way.
    private typealias Built=(items:[PlayItem],start:Int?)
    private final class Once { var done=false;func claim()->Bool { defer { done=true };return !done } }
    private static func wait(_ task:Task<Built,Never>,seconds:Double) async -> Built? {
        let once=Once()
        return await withCheckedContinuation { (continuation:CheckedContinuation<Built?,Never>) in
            Task { @MainActor in let value=await task.value;if once.claim() { continuation.resume(returning:value) } }
            Task { @MainActor in try? await Task.sleep(nanoseconds:UInt64(seconds*1_000_000_000));if once.claim() { continuation.resume(returning:nil) } }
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
        Space: play or pause
        ↑ ↓: jump forward or back (press again to jump further)
        F or double-click: full screen
        + − 0: zoom in, out, whole picture (also pinch or ⌘-scroll)
        Click a song, or its side arrows: change the song view
        C: song colours (Soft, Night, Bright)
        Esc: leave full screen, close the volume or the list

        ⌘↑ ⌘↓: volume up or down, ⌥⌘↓: mute
        ⌘⌫: move the file to the Trash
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
