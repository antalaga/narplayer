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
    private var titleWatch:AnyCancellable?
    init(model:PlayerModel) {
        self.model=model
        super.init(contentRect:NSRect(x:0,y:0,width:1100,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        titleVisibility = .hidden;titlebarAppearsTransparent=true;isReleasedWhenClosed=false
        appearance=NSAppearance(named:.darkAqua);backgroundColor = .black
        collectionBehavior.insert(.fullScreenPrimary);contentMinSize=NSSize(width:640,height:420)
        let hosting=NSHostingView(rootView:MediaPlayerView(model:model).tint(Color.narplayer));hosting.sizingOptions=[]
        contentView=hosting
        // The title (for the Window menu and Mission Control) follows the item on screen.
        titleWatch=model.$navigator.map { $0.item?.url }.removeDuplicates().sink { [weak self] url in
            self?.title=url?.lastPathComponent ?? "Narplayer";self?.representedURL=url
        }
    }
    override func close() { model.close();super.close();onClose();onClose={} }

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
    /// Finder can send one selection in several parts. Parts that arrive close together open one window.
    /// The parts come within a few milliseconds, so a short wait is enough and the window opens quickly.
    private var pending:[URL]=[]
    private var pendingTask:Task<Void,Never>?
    /// Lists being built. While one is built there is no window yet, but the app must not quit.
    private var opening=0

    func applicationWillFinishLaunching(_ notification:Notification) {
        _=RecentItems() // The first document controller made becomes the shared one.
        NSApp.mainMenu=Menus.make()
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        launched=true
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
            if !openedAtLaunch && windows.isEmpty && pending.isEmpty { showOpenPanel() }
        }
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        if !launched { openedAtLaunch=true }
        pending+=urls
        pendingTask?.cancel()
        pendingTask=Task { [weak self] in
            try? await Task.sleep(nanoseconds:150_000_000)
            guard !Task.isCancelled,let self else { return }
            self.openPending()
        }
    }
    /// Opens what Finder (or Nar) sent as one list, in name order and without repeats.
    private func openPending() {
        var seen=Set<URL>()
        let urls=pending.filter { seen.insert($0.standardizedFileURL).inserted }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        pending=[];pendingTask=nil
        if !urls.isEmpty { open(urls) }
    }
    /// A click on the Dock icon with no window open asks for files.
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !flag && windows.allSatisfy({ !$0.isMiniaturized }) { showOpenPanel() }
        return true
    }
    /// The Open panel is a window too. When it closes, the player window is not there yet
    /// (the folder scan still runs), so the app must not quit at that moment.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { opening == 0 && pending.isEmpty }

    /// Plays photos, videos and music in a new window. A folder plays the media inside it.
    /// The folder scan runs off the main actor, so a large folder does not freeze the app.
    func open(_ urls:[URL],remember:Bool=true) {
        guard !urls.isEmpty else { return }
        opening+=1
        Task { [weak self] in
            guard let self else { return }
            let built=await Self.items(for:urls)
            self.opening-=1
            self.present(items:built.items,start:built.start,urls:urls,remember:remember)
        }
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
    private func present(items:[PlayItem],start:Int?,urls:[URL],remember:Bool) {
        guard !items.isEmpty else {
            let alert=NSAlert();alert.messageText="There are no photos, videos or music to play here."
            alert.informativeText=urls.map(\.lastPathComponent).prefix(3).joined(separator:", ");alert.runModal()
            if windows.isEmpty && opening == 0 { NSApp.terminate(nil) }
            return
        }
        if remember { for url in urls.prefix(10) { NSDocumentController.shared.noteNewRecentDocumentURL(url) } }
        let window=PlayerWindow(model:PlayerModel(items:items,start:start))
        windows.append(window)
        window.onClose={ [weak self,weak window] in self?.windows.removeAll { $0 === window } }
        // A new window steps down and right from the last one, so it does not hide it exactly.
        if let last=windows.dropLast().last(where:{ $0.isVisible }) { window.setFrameTopLeftPoint(window.cascadeTopLeft(from:NSPoint(x:last.frame.minX,y:last.frame.maxY))) }
        else { window.center() }
        fit(window)
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    private func fit(_ window:NSWindow) {
        guard let visible=(window.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx:16,dy:16) else { return }
        var frame=window.frame
        frame.size.width=min(frame.width,visible.width);frame.size.height=min(frame.height,visible.height)
        frame.origin.x=min(max(frame.minX,visible.minX),visible.maxX-frame.width);frame.origin.y=min(max(frame.minY,visible.minY),visible.maxY-frame.height)
        window.setFrame(frame,display:false)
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
    let application=NSApplication.shared
    let delegate=AppDelegate()
    application.delegate=delegate
    application.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { application.run() }
}
