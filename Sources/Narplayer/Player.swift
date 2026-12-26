import SwiftUI
import AppKit
import AVFoundation
import ImageIO
import QuickLookThumbnailing
import NarplayerCore
import Combine
import UniformTypeIdentifiers

/// Carries a decoded picture from the background task to the main actor. The image is made in the
/// task and is only read after that, so the transfer is safe.
struct PictureBox:@unchecked Sendable {
    let image:NSImage?
}

/// A decoded photo and the size it was decoded for. A copy made for a smaller window is not used
/// in a larger one, so a photo never shows with fewer pixels than the window needs.
private final class CachedPicture {
    let image:NSImage
    let maxPixel:Int
    init(image:NSImage,maxPixel:Int) { self.image=image;self.maxPixel=maxPixel }
}

/// Plays a mix of photos, videos and sound, one after another.
/// → or swipe left: next. ← or swipe right: previous. Scroll up or down: volume. Space: play or pause. ↑ ↓: jump forward or back.
@MainActor final class PlayerModel:ObservableObject {
    @Published private(set) var navigator:PlayNavigator { didSet { refreshListed() } }
    @Published var image:NSImage?
    @Published var player:AVPlayer?
    @Published var preparing=false
    @Published var failure:String?
    @Published var duration=0.0
    @Published var artwork:NSImage?
    @Published var title=""
    @Published var artist=""
    /// Loudness over the whole song, for the moving waves.
    @Published var peaks:[Float]=[]
    /// The song's energy and beats, for the views that move with the rhythm.
    @Published var rhythm=Rhythm()
    @Published private(set) var classicAudio = ClassicAudio()
    /// What the audio view shows. Click it or use the side arrows to change scenes.
    @Published private(set) var visual:SongScene
    /// A short note on screen after a jump, such as "+10 s".
    @Published var jumpNote:String?
    /// The colour mood of the song views. It is remembered.
    @Published var colours:SongColours { didSet { UserDefaults.standard.set(colours.rawValue,forKey:"playerColours") } }
    /// The colour family of the song views, as chosen in Settings › Audio.
    @Published var palette=SongPalette(rawValue:UserDefaults.standard.string(forKey:SongPalette.key) ?? "") ?? .dawn
    /// Zoom and pan of the photo or video. A new item starts unzoomed.
    @Published var zoom=ZoomTransform()
    /// Turned, mirrored or brighter, as chosen in Adjust. Each file keeps its look while the window is open.
    @Published var look=Look() { didSet { if look != oldValue,let url=item?.url { looks[url]=look == Look() ? nil:look } } }
    private var looks:[URL:Look]=[:]
    func look(for url:URL)->Look { looks[url] ?? Look() }
    func rotate(clockwise:Bool) { guard canZoom else { return };look.rotate(clockwise:clockwise) }
    /// The Adjust panel, at the top of the window.
    @Published var adjustShown=false
    /// The picture under a sideways swipe, and a photo that came in with it (it must not fade in again).
    let slide=StageSlide()
    private(set) var landed:NSImage?
    /// The stage's size and its frame in the window (top-left origin), for zooming at the pointer.
    var stageFrame=CGRect.zero
    /// The window's size when it opens. The first photo is decoded for it before the stage is laid out.
    var plannedSize=CGSize.zero
    /// True while the window is in full screen (or going into it). The room around the picture then glows with its colours.
    @Published var fullScreen=false
    /// The first frame of the video the window opened with. It shows until the video has a frame of its own.
    @Published private(set) var poster:(url:URL,image:NSImage)?
    /// Sound level from 0 to 2 (200 %), and mute. Past 100 % the sound is boosted (see VolumeBoost).
    /// Both are remembered, but only up to 100 %, so a new window never starts very loud.
    @Published var volume:Float { didSet { applyVolume();UserDefaults.standard.set(min(1,volume),forKey:"playerVolume") } }
    @Published var muted:Bool { didSet { player?.isMuted=muted;UserDefaults.standard.set(muted,forKey:"playerMuted") } }
    /// The playlist search: names, folders, and song and video tags, inside the chosen filter.
    @Published var search="" { didSet { refreshListed() } }
    /// The playlist beside the picture. It is always closed when the player opens.
    @Published var listShown=false
    /// Settings, in a panel on the right side of the window.
    @Published var settingsShown=false
    /// Goes up by one to open the list and put the cursor in its search field (⌘F).
    @Published var searchRequest=0
    /// What the playlist shows for each file: title, artist, album, length, size. Read in the background.
    @Published private(set) var info:[URL:ItemInfo]=[:] {
        didSet {
            updateSearchText(oldValue:oldValue)
            if !search.trimmingCharacters(in:.whitespaces).isEmpty { refreshListed() }
        }
    }
    /// The rows of the playlist: the filtered items that match the search. Kept until something changes,
    /// so a time update does not filter the whole list again.
    @Published private(set) var listed:[Int]=[]
    /// Time and play state. Views that show them observe this small object, not the whole model.
    let clock=PlaybackClock()
    /// Folded path and tags for each file, so typing a search does not fold the whole list again.
    private var searchText:[URL:String]=[:]
    /// The last few photos and the ones next to the current photo, already decoded, so moving on is quick.
    private let pictureCache:NSCache<NSURL,CachedPicture>={
        let cache=NSCache<NSURL,CachedPicture>()
        cache.countLimit=6
        cache.totalCostLimit=160*1024*1024
        return cache
    }()
    /// Photos being decoded now. A photo asked for again while it decodes waits for the same work.
    private var decoding:[URL:(maxPixel:Int,task:Task<PictureBox,Never>)]=[:]
    /// Full-resolution photos, used only after a zoom. They are large, so only a couple stay.
    private let fullPictureCache:NSCache<NSURL,NSImage>={
        let cache=NSCache<NSURL,NSImage>()
        cache.countLimit=2
        cache.totalCostLimit=192*1024*1024
        return cache
    }()
    private var fullPictureTask:Task<Void,Never>?
    private var fullPictureURL:URL?
    private var infoTask:Task<Void,Never>?
    private var infoGeneration=UUID()
    /// Rows that just appeared on screen. Their details are read before the rest of the list.
    private var infoPriority:[URL]=[]
    private var closed=false
    private var token=CancellationToken()
    private var endObserver:NSObjectProtocol?
    private var failureObserver:NSObjectProtocol?
    private var statusObserver:NSKeyValueObservation?
    private var generation=UUID()
    private var pendingSeek:(id:UUID,target:Double)?
    private var jumpCount=0,jumpDirection=0,lastJump=Date.distantPast
    private var noteTask:Task<Void,Never>?
    private var volumeGate=VolumeGate()
    /// The boost past 100 %, and the item that already has it.
    private let boost=VolumeBoost()
    private weak var boostedItem:AVPlayerItem?
    /// Sample frames the boost has handled (for the self-test).
    var boostedFrames:Int { boost.frames }

    /// `start` is the item to show first (also with shuffle on).
    init(items:[PlayItem],start:Int?=nil) {
        let defaults=UserDefaults.standard
        navigator=PlayNavigator(items:items,filter:.all,shuffle:defaults.bool(forKey:PlayerSettings.shuffleKey),repeats:PlayerSettings.repeats)
        visual=PlayerSettings.songView
        colours=SongColours(rawValue:defaults.integer(forKey:"playerColours")) ?? .soft
        volume=min(1,max(0,defaults.object(forKey:"playerVolume") as? Float ?? 1))
        muted=defaults.bool(forKey:"playerMuted")
        if let start { navigator.jump(to:start) }
        refreshListed()
        watchNowPlaying()
        // The Settings window changes shuffle, the end of the list, the song view and colours; open players follow.
        settingsWatch=NotificationCenter.default.addObserver(forName:UserDefaults.didChangeNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.followSettings() }
        }
    }
    private var settingsWatch:NSObjectProtocol?
    private var nowPlayingWatch:AnyCancellable?
    /// Control Center and the media keys follow what plays. Changes that come together are sent once.
    private func watchNowPlaying() {
        nowPlayingWatch=Publishers.MergeMany(
            clock.$playing.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            $duration.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            $title.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            $artist.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            $artwork.map { _ in () }.eraseToAnyPublisher(),
            $player.map { _ in () }.eraseToAnyPublisher()
        ).debounce(for:.milliseconds(60),scheduler:DispatchQueue.main).sink { [weak self] in
            MainActor.assumeIsolated { if let self,!self.closed { NowPlaying.shared.update(self) } }
        }
    }
    private func followSettings() {
        let defaults=UserDefaults.standard
        if PlayerSettings.repeats != navigator.repeats { navigator.repeats=PlayerSettings.repeats }
        if defaults.bool(forKey:PlayerSettings.shuffleKey) != navigator.shuffle { navigator.setShuffle(defaults.bool(forKey:PlayerSettings.shuffleKey)) }
        let view=PlayerSettings.songView
        if view != visual { visual=view }
        if let mood=SongColours(rawValue:defaults.integer(forKey:PlayerSettings.songColoursKey)),mood != colours { colours=mood }
        let family=SongPalette(rawValue:defaults.string(forKey:SongPalette.key) ?? "") ?? .dawn
        if family != palette { palette=family }
    }
    var item:PlayItem? { navigator.item }
    var shuffle:Bool {
        get { navigator.shuffle }
        set { navigator.setShuffle(newValue);UserDefaults.standard.set(newValue,forKey:PlayerSettings.shuffleKey) }
    }
    var filter:PlayFilter {
        get { navigator.filter }
        set { let before=navigator.current;navigator.setFilter(newValue);if navigator.current != before { load() } }
    }
    /// "3 / 12": the place in the list. The arrows go around: after the last item comes the first.
    var counter:String { let place=navigator.place;return "\(place.index) / \(place.count)" }

    func next() { step { $0.next() } wrapped:{ $0<$1 } }
    func previous() { step { $0.previous() } wrapped:{ $0>$1 } }
    /// Going around the end of the list shows the new place for a moment, so the jump is not a surprise.
    private func step(_ move:(inout PlayNavigator)->Bool,wrapped:(Int,Int)->Bool) {
        let before=navigator.current
        guard move(&navigator) else { return }
        load()
        if !shuffle,navigator.place.count>2,let before,let now=navigator.current,wrapped(now,before) { showNote(counter) }
    }
    /// A found item can be outside the filter; then the filter goes back to All so the arrows reach it.
    func jump(to index:Int) {
        guard navigator.items.indices.contains(index) else { return }
        if !navigator.filter.allows(navigator.items[index].kind) { navigator.setFilter(.all) }
        navigator.jump(to:index);load()
    }
    /// The rows of the playlist: the filtered items that match the search. Rebuilt only when the
    /// search, the filter, the list or the details change.
    private func refreshListed() {
        let query=search.trimmingCharacters(in:.whitespaces)
        let next:[Int]
        if query.isEmpty {
            next=navigator.visible
        } else {
            let words=PlaySearch.words(query)
            next=navigator.visible.filter { index in
                PlaySearch.matches(words,folded:foldedSearchText(for:navigator.items[index].url))
            }
        }
        if next != listed { listed=next }
    }
    private func foldedSearchText(for url:URL)->String {
        if let text=searchText[url] { return text }
        let text=Self.foldedSearchText(url,info[url])
        searchText[url]=text
        return text
    }
    private static func foldedSearchText(_ url:URL,_ tags:ItemInfo?)->String {
        PlaySearch.fold((PlaySearch.pathFields(url)+[tags?.title,tags?.artist,tags?.album].compactMap { $0 }).joined(separator:" "))
    }
    private func updateSearchText(oldValue:[URL:ItemInfo]) {
        for (url,tags) in info {
            let old=oldValue[url]
            if old == nil || old?.title != tags.title || old?.artist != tags.artist || old?.album != tags.album {
                searchText[url]=Self.foldedSearchText(url,tags)
            }
        }
        if info.count < oldValue.count {
            let live=Set(info.keys)
            searchText=searchText.filter { live.contains($0.key) }
        }
    }
    /// The name a row shows: the song or video title from its tags, else the file name.
    func title(_ index:Int)->String {
        let url=navigator.items[index].url
        return info[url]?.title ?? url.deletingPathExtension().lastPathComponent
    }
    /// The details a row shows when the pointer rests on it.
    func details(_ index:Int)->String {
        let entry=navigator.items[index],about=info[entry.url]
        var lines=[entry.url.lastPathComponent]
        let who=[about?.artist,about?.album].compactMap { $0 }.filter { !$0.isEmpty }
        if !who.isEmpty { lines.append(who.joined(separator:" · ")) }
        var facts:[String]=[]
        if let size=about?.pixels { facts.append("\(size.width) × \(size.height)") }
        if let seconds=about?.duration,seconds>0 { facts.append(Self.clock(seconds)) }
        if let bytes=about?.bytes { facts.append(ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)) }
        if !facts.isEmpty { lines.append(facts.joined(separator:" · ")) }
        lines.append((entry.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
        return lines.joined(separator:"\n")
    }
    static func clock(_ seconds:Double)->String { let s=Int(max(0,seconds));return s >= 3600 ? String(format:"%d:%02d:%02d",s/3600,s%3600/60,s%60):String(format:"%d:%02d",s/60,s%60) }

    /// Adds files at the end of the list; the current item keeps playing. The folder scan runs
    /// off the main actor, so a large folder does not freeze the window.
    func add(_ urls:[URL]) {
        Task { await addAsync(urls) }
    }
    /// Adds files and waits for the scan. The self-test uses this to check the result at once.
    func addAsync(_ urls:[URL]) async {
        let items=await Task.detached(priority:.userInitiated) { MediaPlaylist.items(from:urls) }.value
        guard !closed else { return }
        let before=navigator.current
        guard navigator.append(items)>0 else { return }
        if before == nil { load() }
        readInfo()
    }
    /// The picture that came in beside the last one takes its place (see StageSlide).
    func land(_ page:StageSlide.Page,forward:Bool) {
        // The list changed while the picture moved: take a normal step.
        guard page.navigator.items == navigator.items,page.navigator.filter == navigator.filter else { if forward { next() } else { previous() };return }
        // A photo that is not ready yet must not show the last photo in its place.
        image=page.item.kind == .photo ? page.image:nil
        if page.item.kind == .video,let still=page.image { poster=(page.item.url,still) }
        step { $0=page.navigator;return true } wrapped:{ forward ? $0<$1:$0>$1 }
        landed=image
    }
    /// The picture of an item beside the current one: ready now, or being made.
    func slidePicture(_ item:PlayItem)->(image:NSImage?,work:Task<PictureBox,Never>?) {
        switch item.kind {
        case .photo:
            let maxPixel=Self.pictureBasePixel(stage:stageFrame)
            if let known=cachedPicture(item.url,maxPixel:maxPixel) { return (known,nil) }
            return (nil,decodePicture(item.url,maxPixel:maxPixel,priority:.userInitiated))
        case .video:
            let url=item.url,longest=CGFloat(Self.pictureBasePixel(stage:stageFrame))
            return (nil,Task.detached(priority:.userInitiated) { PictureBox(image:await Opening.firstFrame(AVURLAsset(url:url),longest:longest).map { NSImage(cgImage:$0,size:.zero) }) })
        case .audio: return (nil,nil)
        }
    }
    /// Files dropped on the picture: they join the list and the first one shows at once.
    func play(_ urls:[URL]) { Task { await playAsync(urls) } }
    func playAsync(_ urls:[URL]) async {
        let items=await Task.detached(priority:.userInitiated) { MediaPlaylist.items(from:urls) }.value
        guard !closed else { return }
        guard let first=items.first?.url.standardizedFileURL else { showNote("Nothing to play here");return }
        navigator.append(items)
        if let index=navigator.items.firstIndex(where:{ $0.url.standardizedFileURL == first }) { jump(to:index) }
        readInfo()
    }
    /// The list becomes these items (a Finder selection that came in parts). The item on screen stays.
    func replaceList(_ items:[PlayItem]) {
        guard !closed,!items.isEmpty else { return }
        let shown=item?.url
        var next=PlayNavigator(items:items,filter:navigator.filter,shuffle:navigator.shuffle,repeats:navigator.repeats)
        if let shown,let index=items.firstIndex(where:{ $0.url == shown }) {
            next.jump(to:index);navigator=next
            // The photos beside it are known only now.
            if item?.kind == .photo,image != nil { prefetchNeighbours(maxPixel:Self.pictureBasePixel(stage:stageFrame.isEmpty ? CGRect(origin:.zero,size:plannedSize):stageFrame)) }
        } else { navigator=next;load() }
        readInfo()
    }
    /// Takes items out of the list. The files stay where they are.
    func remove(_ indices:Set<Int>) {
        if navigator.remove(indices) { load() }
    }
    /// The window's undo manager, for ⌘Z after Move to Trash.
    weak var undoManager:UndoManager?
    /// Moves the item's file to the Trash and takes it out of the list. ⌘Z puts it back.
    func moveToTrash(_ index:Int) {
        guard navigator.items.indices.contains(index) else { return }
        let entry=navigator.items[index],url=entry.url,shown=navigator.current == index
        var trashed:NSURL?
        do {
            try FileManager.default.trashItem(at:url,resultingItemURL:&trashed)
        } catch {
            let alert=NSAlert();alert.alertStyle = .warning
            alert.messageText="“\(url.lastPathComponent)” could not be moved to the Trash."
            alert.informativeText=error.localizedDescription
            alert.runModal();return
        }
        // Find the item again: the list can change while the file moves.
        if let now=navigator.items.firstIndex(where:{ $0.url == url }) { remove([now]) }
        if let trashed=trashed as URL?,let undoManager {
            undoManager.registerUndo(withTarget:self) { model in
                MainActor.assumeIsolated { model.putBack(entry,from:trashed,at:index,show:shown) }
            }
            undoManager.setActionName("Move to Trash")
            showNote("Moved to the Trash  ·  ⌘Z to undo",seconds:2.5)
        } else { showNote("Moved to the Trash") }
    }
    /// Undo of Move to Trash: the file goes back to its folder and its place in the list.
    private func putBack(_ entry:PlayItem,from trashed:URL,at index:Int,show:Bool) {
        guard !closed else { return }
        do {
            try FileManager.default.moveItem(at:trashed,to:entry.url)
        } catch {
            let alert=NSAlert();alert.alertStyle = .warning
            alert.messageText="“\(entry.url.lastPathComponent)” could not be put back."
            alert.informativeText=error.localizedDescription
            alert.runModal();return
        }
        let empty=navigator.current == nil
        let place=navigator.insert(entry,at:index)
        if show || empty { jump(to:place) }
        readInfo()
        showNote("Put back")
    }
    /// Volume up or down by `step`, with a short note on screen. A change of volume ends mute.
    /// It stops at 100 %; pushing up a couple more times goes louder, up to 200 % (see VolumeGate).
    func changeVolume(by step:Float) {
        guard item?.kind != .photo else { return }
        volume=volumeGate.next(from:volume,step:step,time:ProcessInfo.processInfo.systemUptime);if muted { muted=false }
        showNote("Volume \(Int((volume*100).rounded())) %")
    }
    func toggleMute() {
        guard item?.kind != .photo else { return }
        muted.toggle();showNote(muted ? "Sound off":"Sound on")
    }
    func stopIndexing() {
        infoGeneration=UUID()
        infoTask?.cancel();infoTask=nil
        infoPriority.removeAll()
    }
    /// The window is going away. Stop the player and refuse any scan that is still running.
    func close() { closed=true;stop();stopIndexing();NowPlaying.shared.release(self) }
    /// A row just appeared. Read its details before the rest of the list.
    func requestInfo(for index:Int) {
        guard navigator.items.indices.contains(index) else { return }
        let url=navigator.items[index].url
        guard info[url] == nil,!infoPriority.contains(url) else { return }
        infoPriority.append(url)
        readInfo()
    }
    /// Reads the details of the rows on screen first, then the rest of the list, a batch at a time.
    /// Work pauses when the playlist is closed; opening it again continues where it stopped.
    func readInfo() {
        guard infoTask == nil,listShown else { return }
        let current=UUID();infoGeneration=current
        infoTask=Task { [weak self] in
            guard let self else { return }
            defer { if self.infoGeneration == current { self.infoTask=nil } }
            var batch=self.pendingInfo(limit:20)
            while !batch.isEmpty {
                if Task.isCancelled || !self.listShown || self.infoGeneration != current { return }
                var found:[URL:ItemInfo]=[:]
                for entry in batch {
                    if Task.isCancelled || !self.listShown || self.infoGeneration != current { return }
                    found[entry.url]=await ItemInfo.read(entry)
                }
                if Task.isCancelled { return }
                self.info.merge(found) { $1 }
                if !self.listShown || self.infoGeneration != current { return }
                batch=self.pendingInfo(limit:100)
            }
        }
    }
    private func pendingInfo(limit:Int)->[PlayItem] {
        var result:[PlayItem]=[],seen=Set<URL>()
        func add(_ item:PlayItem) {
            guard info[item.url] == nil,seen.insert(item.url).inserted else { return }
            result.append(item)
        }
        while !infoPriority.isEmpty,result.count<limit {
            let url=infoPriority.removeFirst()
            if let item=navigator.items.first(where:{ $0.url == url }) { add(item) }
        }
        if let current=navigator.current,navigator.items.indices.contains(current) { add(navigator.items[current]) }
        for index in listed {
            guard result.count<limit else { return result }
            if navigator.items.indices.contains(index) { add(navigator.items[index]) }
        }
        for item in navigator.items {
            guard result.count<limit else { break }
            add(item)
        }
        return result
    }
    /// Stores details read for one file, such as for Metadata while the list is closed.
    func storeInfo(_ info:ItemInfo,for url:URL) { self.info[url]=info }

    func togglePlay() {
        guard let player,item?.kind != .photo else { return }
        if player.rate == 0 { if duration>0,clock.time >= duration-0.05 { seek(0) };player.play() } else { player.pause() }
    }
    func seek(_ seconds:Double) {
        guard let player,seconds.isFinite,duration>0 else { return }
        let target=min(duration,max(0,seconds))
        let id=UUID()
        pendingSeek=(id,target)
        clock.time=target
        player.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero) { [weak self,weak player] _ in
            Task { @MainActor in
                guard let self,let player,self.player === player,self.pendingSeek?.id == id else { return }
                self.pendingSeek=nil
                NowPlaying.shared.update(self)
            }
        }
    }
    func updateTime(_ seconds:Double,from source:AVPlayer) {
        guard player === source,pendingSeek == nil,seconds.isFinite else { return }
        clock.time=seconds
    }
    /// ↑ jumps forward and ↓ back. Quick presses in a row jump further: 5, 10, 15, 30, 60 seconds.
    func jump(forward:Bool) {
        guard let player,item?.kind != .photo,duration>0 else { return }
        let direction=forward ? 1:-1
        if Date().timeIntervalSince(lastJump)>1.2 || direction != jumpDirection { jumpCount=0 }
        jumpCount+=1;jumpDirection=direction;lastJump=Date()
        let steps:[Double]=[5,10,15,30,60],amount=steps[min(jumpCount,steps.count)-1]
        // Rapid presses can arrive before AVPlayer finishes the previous seek.
        let time=player.currentTime().seconds
        let now=pendingSeek?.target ?? (time.isFinite ? time:clock.time)
        let target=max(0,min(max(0,duration-0.1),now+Double(direction)*amount))
        seek(target)
        jumpNote="\(forward ? "+":"−")\(Int(amount)) s"
        noteTask?.cancel();noteTask=Task { try? await Task.sleep(nanoseconds:900_000_000);if !Task.isCancelled { jumpNote=nil } }
    }
    /// The next or previous song view, with its name shown for a moment.
    func selectVisual(_ scene: SongScene) {
        visual = scene
        UserDefaults.standard.set(scene.rawValue, forKey: PlayerSettings.songViewKey)
    }

    func nextVisual() { selectVisual(visual.advanced(by:1));showNote(visual.name) }
    /// The next colour mood for the song views, with its name shown for a moment.
    func nextColours() { chooseColours(SongColours(rawValue:(colours.rawValue+1) % SongColours.allCases.count) ?? .soft) }
    func chooseColours(_ mood:SongColours) { colours=mood;showNote("Colours: \(mood.name)") }
    func previousVisual() { selectVisual(visual.advanced(by:-1));showNote(visual.name) }

    // MARK: Zoom

    var canZoom:Bool { item?.kind == .photo || item?.kind == .video }
    /// Zooms by `factor` around `anchor` (a point in the window, top-left origin), or around the middle.
    /// The point under the anchor stays where it is, so the picture grows toward the pointer.
    func zoom(by factor:CGFloat,at anchor:CGPoint?=nil,animated:Bool) {
        guard canZoom,factor.isFinite,factor>0 else { return }
        let old=zoom.scale,new=min(ZoomTransform.maximum,max(1,old*factor))
        guard abs(new-old)>0.0001 else { return }
        let a=anchor.map { CGPoint(x:$0.x-stageFrame.midX,y:$0.y-stageFrame.midY) } ?? .zero
        let ratio=new/old
        var next=ZoomTransform(scale:new,offset:CGSize(width:a.x-(a.x-zoom.offset.width)*ratio,height:a.y-(a.y-zoom.offset.height)*ratio),animated:animated)
        next.clamp(to:stageFrame.size)
        zoom=next
        if item?.kind == .photo { upgradePhotoIfNeeded() }
        showNote("\(Int((new*100).rounded())) %")
    }
    func zoomStep(_ steps:Int) { zoom(by:pow(1.25,CGFloat(steps)),animated:true) }
    func resetZoom(animated:Bool=true) {
        guard zoom.scale != 1 || zoom.offset != .zero else { return }
        zoom=ZoomTransform(scale:1,offset:.zero,animated:animated);showNote("100 %")
    }
    /// Moves a zoomed picture. `delta` is in points, y down.
    func pan(by delta:CGSize) {
        guard zoom.scale>1 else { return }
        var next=ZoomTransform(scale:zoom.scale,offset:CGSize(width:zoom.offset.width+delta.width,height:zoom.offset.height+delta.height),animated:false)
        next.clamp(to:stageFrame.size);zoom=next
    }
    func showNote(_ text:String,seconds:Double=0.9) {
        jumpNote=text
        noteTask?.cancel();noteTask=Task { try? await Task.sleep(nanoseconds:UInt64(seconds*1_000_000_000));if !Task.isCancelled { jumpNote=nil } }
    }

    /// Shows the current item in the view that fits its kind.
    func load(openingAsset:AVURLAsset?=nil) {
        let previousPhoto=image
        stop()
        let current=UUID();generation=current
        guard let item else { return }
        let cancel=CancellationToken();token=cancel
        title=item.url.deletingPathExtension().lastPathComponent;artist="";artwork=nil;failure=nil;duration=0;clock.time=0;clock.playing=false;peaks=[];rhythm=Rhythm();preparing=false
        zoom=ZoomTransform();look=look(for:item.url)
        switch item.kind {
        case .photo:
            let url=item.url
            let stage=stageFrame.isEmpty && plannedSize != .zero ? CGRect(origin:.zero,size:plannedSize):stageFrame
            let maxPixel=Self.pictureBasePixel(stage:stage)
            if let cached=cachedPicture(url,maxPixel:maxPixel) {
                image=cached
                prefetchNeighbours(maxPixel:maxPixel)
                return
            }
            // Until this photo is ready, a smaller copy of it stays on screen, or else the last photo,
            // so there is no black flash between photos.
            let placeholder=cachedPicture(url,maxPixel:0) ?? previousPhoto
            image=placeholder
            preparing=true
            let decode=decodePicture(url,maxPixel:maxPixel,priority:.userInitiated)
            Task {
                let box=await decode.value
                guard generation == current,!cancel.isCancelled else { return }
                preparing=false
                // A full-resolution copy loaded after a quick zoom is not replaced by the smaller one.
                guard image == nil || image === placeholder else { return }
                if let picture=box.image {
                    image=picture
                    prefetchNeighbours(maxPixel:maxPixel)
                } else {
                    image=nil
                    failure="This photo could not be opened."
                }
            }
        case .video,.audio:
            preparing=true
            let url=item.url,kind=item.kind
            if poster != nil,poster?.url != url { poster=nil }
            // One asset for the player, the playability check, the duration and the tags. The player starts
            // at once and the check runs beside it, so a good file does not wait for the check to finish.
            let asset=openingAsset ?? AVURLAsset(url:url)
            let playerItem=AVPlayerItem(asset:asset)
            let player=AVPlayer(playerItem:playerItem);player.volume=min(1,volume);player.isMuted=muted;self.player=player
            applyVolume()
            endObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:playerItem,queue:.main) { [weak self, weak player] _ in
                Task { @MainActor in
                    guard let self,let player,self.player === player,self.generation == current else { return }
                    // As chosen in Settings: the next item, the same one again, or stop here.
                    switch PlayerSettings.end(for:kind) {
                    case .next: self.next()
                    case .again: self.seek(0);player.play()
                    case .stop: break
                    }
                }
            }
            // The spinner stays until the item can play; a failure shows its reason.
            statusObserver=playerItem.observe(\.status,options:[.initial,.new]) { [weak self] item,_ in
                let status=item.status
                guard status != .unknown else { return }
                Task { @MainActor in
                    guard let self,self.player?.currentItem === item,self.generation == current else { return }
                    if status == .readyToPlay { OpenTiming.mark("ready") }
                    self.preparing=false
                    if status == .failed,self.failure == nil {
                        self.failure=Self.playbackFailure(item.error)
                        self.player?.pause()
                    }
                }
            }
            failureObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemFailedToPlayToEndTime,object:playerItem,queue:.main) { [weak self] note in
                Task { @MainActor in
                    guard let self,self.player?.currentItem === playerItem,self.failure == nil else { return }
                    let error=note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                    self.preparing=false
                    self.failure=Self.playbackFailure(error)
                    self.player?.pause()
                }
            }
            player.play()
            Task { [self] in
                if let problem=await NativeMedia.problem(asset) {
                    guard generation == current,!cancel.isCancelled else { return }
                    // The file cannot play here: let go of the player and say why.
                    dropPlayer()
                    preparing=false;failure=problem;return
                }
                guard generation == current,!cancel.isCancelled else { return }
                if let length=try? await asset.load(.duration).seconds,length.isFinite,generation == current { duration=length }
                if item.kind == .audio {
                    let analysis=Task.detached(priority:.utility) {
                        try await NativeMedia.songAnalysis(url,isCancelled:{ cancel.isCancelled })
                    }
                    await readTags(asset,duration:duration,current:current)
                    if let found=try? await analysis.value,generation == current,!cancel.isCancelled {
                        peaks=found.peaks;rhythm=found.rhythm;classicAudio=found.classicAudio
                    }
                }
            }
        }
    }
    func stop() {
        slide.reset();landed=nil
        pendingSeek=nil;lastJump = .distantPast
        token.cancel()
        generation=UUID()
        fullPictureTask?.cancel();fullPictureTask=nil;fullPictureURL=nil
        dropPlayer()
        image=nil;preparing=false;failure=nil;title="";artist="";artwork=nil;duration=0
        clock.time=0;clock.playing=false;peaks=[];rhythm=Rhythm();classicAudio=ClassicAudio();zoom=ZoomTransform()
        noteTask?.cancel();noteTask=nil;jumpNote=nil
    }
    /// The player plays up to 100 %; the boost adds the rest. The boost is added to an item only when it is first needed.
    private func applyVolume() {
        player?.volume=min(1,volume)
        boost.gain=max(1,volume)
        guard volume>1,let item=player?.currentItem,boostedItem !== item else { return }
        boostedItem=item
        let boost=boost
        Task { [weak item] in
            guard let item,let tracks=try? await item.asset.loadTracks(withMediaType:.audio),!tracks.isEmpty,let mix=boost.audioMix(for:tracks) else { return }
            item.audioMix=mix
        }
    }
    /// Stops the player and removes its observers.
    private func dropPlayer() {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver);self.endObserver=nil }
        if let failureObserver { NotificationCenter.default.removeObserver(failureObserver);self.failureObserver=nil }
        statusObserver?.invalidate();statusObserver=nil
        player?.pause();player?.replaceCurrentItem(with:nil);player=nil
    }
    private func readTags(_ asset:AVURLAsset,duration:Double,current:UUID) async {
        let url=asset.url
        guard let metadata=try? await asset.load(.commonMetadata),generation == current else { return }
        var newTitle:String?,newArtist:String?,newAlbum:String?,newArtwork:NSImage?
        for entry in metadata {
            guard generation == current else { return }
            switch entry.commonKey {
            case .commonKeyTitle?: if let value=try? await entry.load(.stringValue),!value.isEmpty { newTitle=value }
            case .commonKeyArtist?: if let value=try? await entry.load(.stringValue) { newArtist=value }
            case .commonKeyAlbumName?: if let value=try? await entry.load(.stringValue) { newAlbum=value }
            case .commonKeyArtwork?: if let data=try? await entry.load(.dataValue) { newArtwork=NSImage(data:data) }
            default: break
            }
        }
        guard generation == current else { return }
        if let newTitle { title=newTitle }
        if let newArtist { artist=newArtist }
        if let newArtwork { artwork=newArtwork }
        // The current song is already read here; the playlist can use the same details.
        var entry=info[url] ?? ItemInfo()
        if let newTitle { entry.title=newTitle }
        if let newArtist { entry.artist=newArtist }
        if let newAlbum { entry.album=newAlbum }
        if entry.duration == nil,duration>0 { entry.duration=duration }
        if entry.bytes == nil { entry.bytes=(try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize).map(Int64.init) }
        info[url]=entry
    }
    private func cachedPicture(_ url:URL,maxPixel:Int)->NSImage? {
        guard let entry=pictureCache.object(forKey:url as NSURL),entry.maxPixel >= maxPixel else { return nil }
        return entry.image
    }
    /// Decodes a photo in the background and keeps it in the cache. Work already running for the same
    /// photo (at the same size or larger) is shared, so a prefetched photo is not decoded twice.
    private func decodePicture(_ url:URL,maxPixel:Int,priority:TaskPriority)->Task<PictureBox,Never> {
        if let running=decoding[url],running.maxPixel >= maxPixel { return running.task }
        let task=Task.detached(priority:priority) { PictureBox(image:Self.picture(url,maxPixel:maxPixel)) }
        track(task,url:url,maxPixel:maxPixel)
        return task
    }
    /// The window opened with this photo, already decoding (see Opening). The first load waits for the same work.
    func adoptPicture(_ task:Task<PictureBox,Never>,url:URL,maxPixel:Int) {
        guard decoding[url] == nil,cachedPicture(url,maxPixel:maxPixel) == nil else { return }
        track(task,url:url,maxPixel:maxPixel)
    }
    func showPoster(_ image:NSImage?,for url:URL) {
        guard let image,item?.url == url else { return }
        poster=(url,image)
    }
    /// Keeps a decode in `decoding` while it runs, then puts its picture in the cache.
    private func track(_ task:Task<PictureBox,Never>,url:URL,maxPixel:Int) {
        decoding[url]=(maxPixel,task)
        Task { [weak self] in
            let box=await task.value
            guard let self else { return }
            if self.decoding[url]?.task == task { self.decoding[url]=nil }
            guard !self.closed,let picture=box.image else { return }
            if let old=self.pictureCache.object(forKey:url as NSURL),old.maxPixel>maxPixel { return }
            self.pictureCache.setObject(CachedPicture(image:picture,maxPixel:maxPixel),forKey:url as NSURL,cost:Self.pictureCost(picture))
            // In full screen, the glow is drawn now too, so the photo shows with it at once.
            if self.fullScreen,!self.stageFrame.isEmpty {
                let stage=self.stageFrame.size,box=Ambient.Box(picture)
                Task.detached(priority:.utility) { _=Ambient.photoGlow(box.value,stage:stage) }
            }
        }
    }
    /// Decodes the photos just after and before the current one, at the same size, so the arrows and
    /// the scroll wheel show them at once. With shuffle the next item is not known yet; only the way back is.
    /// A very large window prefetches less, so the current photo stays in the cache.
    private func prefetchNeighbours(maxPixel:Int) {
        var targets:[PlayItem]=[]
        if !navigator.shuffle { var ahead=navigator;if ahead.next(),let next=ahead.item { targets.append(next) } }
        var back=navigator;if back.previous(),let previous=back.item { targets.append(previous) }
        let estimate=max(1,maxPixel*maxPixel*3)
        let room=max(0,pictureCache.totalCostLimit/estimate-1)
        for target in targets.filter({ $0.kind == .photo && $0.url != item?.url }).prefix(room) where cachedPicture(target.url,maxPixel:maxPixel) == nil {
            _=decodePicture(target.url,maxPixel:maxPixel,priority:.utility)
        }
    }
    /// When a photo is zoomed past the base size, load the full-resolution copy once.
    private func upgradePhotoIfNeeded() {
        guard item?.kind == .photo,zoom.scale>1.4,let url=item?.url else { return }
        if let full=fullPictureCache.object(forKey:url as NSURL) {
            if image !== full { Ambient.shareGlow(from:image,to:full);image=full;failure=nil }
            return
        }
        guard fullPictureURL != url else { return }
        fullPictureTask?.cancel()
        fullPictureURL=url
        let current=generation
        fullPictureTask=Task { [weak self] in
            let box=await Task.detached(priority:.userInitiated) { PictureBox(image:Self.pictureFull(url)) }.value
            guard let self,self.generation == current,self.item?.url == url else { return }
            self.fullPictureTask=nil
            self.fullPictureURL=nil
            if let full=box.image {
                self.fullPictureCache.setObject(full,forKey:url as NSURL,cost:Self.pictureCost(full))
                Ambient.shareGlow(from:self.image,to:full)
                self.image=full
                self.failure=nil
            }
        }
    }
    /// A window-sized picture: quick to show even for very large photos. A GIF keeps its frames so it moves.
    nonisolated static func picture(_ url:URL,maxPixel:Int)->NSImage? { decode(url,maxPixel:maxPixel) }
    /// The full picture, loaded only after a zoom.
    nonisolated static func pictureFull(_ url:URL)->NSImage? { decode(url,maxPixel:16384) }
    private nonisolated static func decode(_ url:URL,maxPixel:Int)->NSImage? {
        if url.pathExtension.lowercased() == "gif" { return NSImage(contentsOf:url) }
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else { return NSImage(contentsOf:url) }
        // Decoded here, in the background, so the main thread only has to show it.
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:maxPixel,kCGImageSourceShouldCacheImmediately:true]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return NSImage(contentsOf:url) }
        return NSImage(cgImage:image,size:.zero)
    }
    /// Enough pixels for the window at its current size, before zooming.
    static func pictureBasePixel(stage:CGRect)->Int {
        let screen=NSScreen.main ?? NSScreen.screens.first
        let scale=screen?.backingScaleFactor ?? 2
        let window=NSApp.keyWindow?.contentView?.bounds
        let stageLongest=max(stage.width,stage.height)
        let windowLongest=max(window?.width ?? 0,window?.height ?? 0)
        let screenLongest=max(screen?.frame.width ?? 1920,screen?.frame.height ?? 1080)
        let longest=stageLongest>0 ? stageLongest:(windowLongest>0 ? windowLongest:screenLongest)
        let needed=Int((longest*scale).rounded(.up))
        return min(6144,max(1600,needed))
    }
    private static func pictureCost(_ image:NSImage)->Int {
        guard let rep=image.representations.first else { return 0 }
        return rep.pixelsWide*rep.pixelsHigh*4
    }
    private static func playbackFailure(_ error:Error?)->String {
        if let error, !error.localizedDescription.isEmpty { return "This file could not be played. \(error.localizedDescription)" }
        return "This file could not be played."
    }
}

struct MediaPlayerView:View {
    @StateObject var model:PlayerModel
    @Environment(\.colorScheme) private var colorScheme
    /// The control bar works like the Dock: hidden until the pointer comes to the bottom of the stage.
    @State private var controlsShown=false
    @State private var overControls=false
    @State private var nearBar=false
    @State private var dragSoFar=CGSize.zero
    @State private var hideTask:Task<Void,Never>?
    /// The list is always closed when the player opens. Its width stays as it was left.
    @State private var listWidth=CGFloat(min(560,max(220,UserDefaults.standard.object(forKey:"playerListWidth") as? Double ?? 300)))
    @State private var widthAtStart:CGFloat=0
    @State private var windowWidth:CGFloat=0
    @State private var resizing=false
    @State private var dropTarget=false
    @State private var stageDropTarget=false
    @State private var volumeShown=false
    /// The arrows and title of a song view. They fade a moment after the pointer stops.
    @State private var arrowsShown=false
    @State private var overArrow=false
    @State private var arrowTask:Task<Void,Never>?
    /// Opens with the playlist shown (for the screen audit).
    var openList=false
    @State private var pointerInList=false
    @State private var pointerInSettings=false
    @State private var pointerInAdjust=false
    @FocusState private var searchFocused:Bool
    var body:some View {
        ZStack {
            ZStack {
                // Clear: the window's own colour shows around the picture. In full screen, the background
                // chosen in Settings: the picture's glow, white or black.
                Color.clear
                if model.fullScreen,model.item?.kind == .photo || model.item?.kind == .video {
                    FullScreenBackground(model:model)
                }
                SlidingStage(slide:model.slide,width:{ model.stageFrame.width }) { content }
                    // The picture can be dragged to Finder, Mail or Messages. A zoomed picture moves instead.
                    .overlay {
                        if let item=model.item,model.zoom.scale <= 1 {
                            Color.clear.contentShape(Rectangle()).onDrag { NSItemProvider(object:item.url as NSURL) } preview:{ PlaylistThumbnail(url:item.url,kind:item.kind).frame(width:132,height:96).clipShape(RoundedRectangle(cornerRadius:10)) }
                        }
                    }
                    .contentShape(Rectangle())
                    .background(GeometryReader { proxy in Color.clear.onAppear { model.stageFrame=proxy.frame(in:.global) }.onChange(of:proxy.frame(in:.global)) { model.stageFrame=$0 } })
                    .onTapGesture(count: 2) {
                        if !dismissSidePanels() { NSApp.keyWindow?.toggleFullScreen(nil) }
                    }
                    .onTapGesture(count: 1) {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        if !dismissSidePanels(), model.item?.kind == .audio { model.nextVisual() }
                    }
                    // A zoomed picture follows a drag.
                    .gesture(DragGesture(minimumDistance:2).onChanged { drag in
                        let step=CGSize(width:drag.translation.width-dragSoFar.width,height:drag.translation.height-dragSoFar.height)
                        dragSoFar=drag.translation;model.pan(by:step)
                    }.onEnded { _ in dragSoFar = .zero },including:model.zoom.scale>1 ? .all:.subviews)
                    .contextMenu { itemMenu }
                if model.preparing { DelayedSpinner() }
                if let failure=model.failure {
                    VStack(spacing:8) { Image(systemName:"exclamationmark.triangle").font(.system(size:30));Text(verbatim:failure).font(.system(size:13)) }
                        .foregroundStyle(.secondary)
                }
                if let note=model.jumpNote {
                    Text(verbatim:note).font(.system(size:22,weight:.semibold,design:.rounded)).foregroundStyle(.primary)
                        .padding(.horizontal,18).padding(.vertical,10).background(.ultraThinMaterial,in:Capsule())
                }
                if model.item?.kind == .audio {
                    HStack {
                        viewArrow("chevron.left",help:"Previous view") { model.previousVisual() }
                        Spacer()
                        viewArrow("chevron.right",help:"Next view") { model.nextVisual() }
                    }.padding(.horizontal,22).padding(.bottom,40).environment(\.colorScheme,.dark)
                        .opacity(arrowsShown ? 1:0).allowsHitTesting(arrowsShown)
                }
            }.frame(minWidth:0,maxWidth:.infinity).clipped()
            // Files dropped on the picture show at once and join the list.
            .onDrop(of:[UTType.fileURL],isTargeted:$stageDropTarget) { providers in
                Self.fileURLs(providers) { urls in
                    // The picture on screen, dropped back on itself, changes nothing.
                    if urls.map(\.standardizedFileURL) != [model.item?.url.standardizedFileURL].compactMap({ $0 }) { model.play(urls) }
                };return true
            }
            .overlay { if stageDropTarget { RoundedRectangle(cornerRadius:14,style:.continuous).strokeBorder(.tint,lineWidth:3).padding(8).allowsHitTesting(false) } }
            .overlay(alignment: .top) {
                if model.item?.kind == .audio, !model.title.isEmpty {
                    Text(verbatim: model.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.66), in: Capsule())
                        .frame(maxWidth: 520)
                        .padding(.horizontal, model.listShown || model.settingsShown ? 12 : 84)
                        .frame(maxWidth: .infinity)
                        .padding(.leading, model.listShown ? listWidth + Self.panelGap : 0)
                        .padding(.trailing, model.settingsShown ? Self.settingsWidth + Self.panelGap : 0)
                        .padding(.top, 16)
                        .opacity(arrowsShown ? 1 : 0)
                        .accessibilityHidden(!arrowsShown)
                        .allowsHitTesting(false)
                }
            }
            // The bar shows while the pointer is in the bottom strip of the stage, like the Dock.
            .onContinuousHover(coordinateSpace:.local) { phase in
                if case .active(let point)=phase { nearBar=point.y>model.stageFrame.height-Self.barZone;showArrows() } else { nearBar=false;hideArrows() }
                updateBar()
            }
            // The playlist and Settings float over the picture like curtains: they slide in from their side and
            // cover it, and nothing under them moves. They end above the control bar, so the bar stays in sight.
            HStack(alignment:.top,spacing:Self.panelGap) {
                if model.listShown { playlist.modifier(SidePanelSurface()).frame(width:listWidth).transition(.move(edge:.leading)) }
                Spacer(minLength:0)
                if model.adjustShown {
                    AdjustPanel(model:model).modifier(SidePanelSurface()).frame(maxWidth:Self.adjustWidest).onHover { pointerInAdjust=$0 }
                        .transition(.move(edge:.top).combined(with:.opacity))
                    Spacer(minLength:0)
                }
                if model.settingsShown { settingsPanel.modifier(SidePanelSurface()).frame(width:Self.settingsWidth).transition(.move(edge:.trailing)) }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .padding(.horizontal,Self.panelGap).padding(.top,Self.panelGap).padding(.bottom,Self.panelBottom)
            VStack { Spacer();controls.opacity(controlsShown ? 1:0).allowsHitTesting(controlsShown).animation(.easeOut(duration:0.18),value:controlsShown) }
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { windowWidth=proxy.size.width;clampListWidth() }
                .onChange(of:proxy.size.width) { width in windowWidth=width;clampListWidth() }
        })
        .animation(.easeOut(duration:0.18),value:model.listShown)
        .animation(.easeOut(duration:0.18),value:model.settingsShown)
        .animation(.easeOut(duration:0.18),value:model.adjustShown)
        .background(PlayerKeys(onKey:{ handle($0) },onZoomEvent:{ event,anchor in zoomEvent(event,anchor:anchor) },onScroll:{ step in
            guard !pointerInPanel else { return false }
            if step>0 { model.next() } else { model.previous() };return true
        },onSwipe:{ swipe in
            switch swipe {
            case .move(let dx):
                guard !pointerInPanel || model.slide.active,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
                model.slideMove(by:dx);return true
            case .end(let velocity):
                guard model.slide.active else { return false }
                model.slideEnd(velocity:velocity);return true
            }
        },onVolume:{ amount in
            // Up and down change the volume of a video or a song. A photo has no sound, so nothing happens.
            guard !pointerInPanel,model.item.map({ $0.kind != .photo }) == true else { return false }
            model.changeVolume(by:amount);return true
        }))
        // Minimize keeps the player going; only closing the window stops it (see PlayerWindows).
        .onAppear { introduceBar();if openList { var plain=Transaction();plain.disablesAnimations=true;withTransaction(plain) { model.listShown=true } };if PlayerProbe.active { PlayerProbe.model=model } }
        .onChange(of:volumeShown) { _ in updateBar() }
        .onChange(of:model.item?.kind) { kind in if kind == .photo { volumeShown=false } }
        // A closed list must not leave the pointer marked inside it, or swipes and the scroll wheel stop working.
        .onChange(of:model.listShown) { shown in
            if shown { makeRoom(keepList:true);if !adjustFits { model.adjustShown=false } } else { pointerInList=false;dropTarget=false;model.stopIndexing() }
        }
        .onChange(of:model.settingsShown) { shown in if shown { makeRoom(keepList:false);if !adjustFits { model.adjustShown=false } } else { pointerInSettings=false } }
        // When the panels do not all fit, the one opened last stays.
        .onChange(of:model.adjustShown) { shown in
            guard shown else { pointerInAdjust=false;return }
            if !adjustFits { model.settingsShown=false }
            if !adjustFits { model.listShown=false }
        }
        // ⌘F: the list opens first, then the search field takes the cursor.
        .onChange(of:model.searchRequest) { _ in
            model.listShown=true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { searchFocused=true }
        }
    }
    @ViewBuilder var content:some View {
        switch model.item?.kind {
        case .photo?:
            if let image=model.image { AnimatedImageView(image:image,zoom:model.zoom,look:model.look,landed:model.landed === image) } else { Color.clear }
        case .video?:
            if let player=model.player {
                VideoLayerView(player:player,onTime:{ model.updateTime($0,from:player) },onPlayback:{ if model.player === player { model.clock.playing=$0 } },zoom:model.zoom,look:model.look,poster:model.poster?.url == model.item?.url ? model.poster?.image:nil).id(ObjectIdentifier(player))
            } else { Color.clear }
        case .audio?:
            ZStack {
                Color.black
                AudioVisual(model:model,clock:model.clock).environment(\.colorScheme,.dark)
                if let player=model.player { VideoLayerView(player:player,onTime:{ model.updateTime($0,from:player) },onPlayback:{ if model.player === player { model.clock.playing=$0 } }).frame(width:1,height:1).opacity(0).id(ObjectIdentifier(player)) }
            }
        case nil:
            Text("No photos, videos or music here.").foregroundStyle(.secondary)
        }
    }
    var controls:some View {
        // The main row is the same for every file, so each button is always in one place: the list, Adjust,
        // the arrows with the counter, full screen and Settings. Playing has its own row above it, only for videos and
        // songs: play, the time and the volume. The bar sits on the bottom edge, so the main row never moves.
        let isPhoto=model.item?.kind == .photo
        let isAudio=model.item?.kind == .audio
        let labelColor:Color=isAudio ? .white:.primary
        let place=model.navigator.place
        // Room for the longest counter of this list, so the arrows stay still while stepping.
        let middle=max(56,CGFloat(String(place.count).count*2)*9+20)
        return VStack(spacing:2) {
            if model.item != nil,!isPhoto {
                HStack(spacing:4) {
                    PlayPauseButton(clock:model.clock,enabled:model.player != nil) { model.togglePlay() }
                    PlaybackTimeRow(clock:model.clock,duration:model.duration,labelColor:labelColor,seek:{ model.seek($0) }).disabled(model.duration <= 0)
                    volumeControl
                }.buttonStyle(PlayerButtonStyle())
            }
            HStack(spacing:0) {
                HStack(spacing:6) {
                    toggle("list.bullet",on:model.listShown,help:"Playlist") { model.listShown.toggle() }
                    // A song has no picture to adjust: the button keeps its place, greyed out.
                    toggle("slider.horizontal.3",on:model.adjustShown,help:"Adjust: rotate, brightness (A)") { model.adjustShown.toggle() }
                        .disabled(!model.canZoom && !model.adjustShown)
                }.frame(maxWidth:.infinity,alignment:.leading)
                HStack(spacing:10) {
                    stepButton(forward:false)
                    Text(verbatim:model.counter).font(.system(size:13,weight:.semibold).monospacedDigit()).foregroundStyle(labelColor.opacity(0.85))
                        .lineLimit(1).frame(width:middle).accessibilityLabel("\(place.index) of \(place.count)")
                    stepButton(forward:true)
                }
                HStack(spacing:6) {
                    toggle("arrow.up.left.and.arrow.down.right",on:false,help:"Full screen (F or double-click)") { NSApp.keyWindow?.toggleFullScreen(nil) }
                    toggle("gearshape",on:model.settingsShown,help:"Settings (⌘,)") { model.settingsShown.toggle() }
                }.frame(maxWidth:.infinity,alignment:.trailing)
            }.buttonStyle(PlayerButtonStyle())
        }
        .padding(.horizontal,12).padding(.top,10).padding(.bottom,6)
        .modifier(ClearGlass(radius:18,backing:isAudio ? .black.opacity(0.66):.clear))
        .onHover { overControls=$0;updateBar() }
        .frame(maxWidth:680)
        .padding(.horizontal,20).padding(.bottom,18)
        .environment(\.colorScheme,isAudio ? .dark:colorScheme)
    }
    /// Previous or next: the same page arrows for every file. Greyed out when there is nowhere to go.
    func stepButton(forward:Bool)->some View {
        Button { if forward { model.next() } else { model.previous() } } label:{
            Image(systemName:forward ? "chevron.right":"chevron.left").font(.system(size:18,weight:.semibold)).frame(width:42,height:34)
        }
            .help(forward ? "Next (→ or swipe left)":"Previous (← or swipe right)").accessibilityLabel(forward ? "Next":"Previous")
            .disabled(forward ? !model.navigator.hasNext:!model.navigator.hasPrevious)
    }
    /// A right-click on the picture: the commands for the file on screen.
    @ViewBuilder var itemMenu:some View {
        if model.item != nil {
            let window=NSApp.windows.compactMap { $0 as? PlayerWindow }.first { $0.model === model }
            Button("Copy") { window?.copy(nil) }
            Button("Show in Finder") { window?.showInFinder(nil) }
            Button("Metadata") { window?.showInfo(nil) }
            Divider()
            if model.canZoom {
                Button("Rotate Right") { model.rotate(clockwise:true) }
                Button("Adjust…") { model.adjustShown=true }
                Divider()
            }
            Button(model.listShown ? "Hide Playlist":"Show Playlist") { model.listShown.toggle() }
            Button(model.fullScreen ? "Leave Full Screen":"Enter Full Screen") { window?.toggleFullScreen(nil) }
            Divider()
            Button("Move to Trash") { window?.moveToTrash(nil) }
        }
    }
    /// Settings, on the right side: the same pages as the playlist's look, closed with × or Esc.
    var settingsPanel:some View {
        VStack(spacing:0) {
            Text("Settings").font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity,alignment:.leading)
                .modifier(TrailingButton(symbol:"xmark",help:"Close Settings") { model.settingsShown=false })
                .padding(12)
            Divider()
            SettingsView()
        }
        .foregroundStyle(.primary)
        .onHover { pointerInSettings=$0 }
    }
    /// The items in the selection, with a filter. A click plays an item.
    var playlist:some View {
        VStack(alignment:.leading,spacing:0) {
            VStack(spacing:10) {
                HStack(spacing:6) {
                    Image(systemName:"magnifyingglass").font(.system(size:12)).foregroundStyle(.secondary)
                    TextField("Search",text:$model.search).textFieldStyle(.plain).font(.system(size:13)).focused($searchFocused)
                    if !model.search.isEmpty {
                        Button { model.search="" } label:{ Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Clear the search")
                    }
                }.padding(.horizontal,10).padding(.vertical,7).background(Color.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:8,style:.continuous))
                    .frame(maxWidth:.infinity)
                    .modifier(TrailingButton(symbol:"xmark",help:"Close the list") { model.listShown=false })
                // Only the kinds that are in the selection; nothing to choose when there is one kind.
                if !model.navigator.filters.isEmpty {
                    Picker("Show",selection:Binding(get:{ model.filter },set:{ model.filter=$0 })) {
                        ForEach(model.navigator.filters,id:\.self) { filter in Text(verbatim:Self.filterTitle(filter)).tag(filter) }
                    }.pickerStyle(.segmented).labelsHidden()
                }
            }.padding(12)
            Divider()
            if model.listed.isEmpty {
                Text("Nothing found").font(.system(size:12)).foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(.top,24)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:2) {
                        ForEach(model.listed,id:\.self) { index in
                            PlaylistRow(model:model,index:index,onAdd:{ chooseFiles() }).id(index)
                        }
                    }.padding(8)
                }.contextMenu { Button("Add Files…") { chooseFiles() } }
                .onAppear { if let current=model.navigator.current { proxy.scrollTo(current,anchor:.center) } }
                    .onChange(of:model.navigator.current) { current in if let current { withAnimation { proxy.scrollTo(current,anchor:.center) } } }
            }
        }
        .foregroundStyle(.primary)
        .overlay(alignment:.trailing) { resizeHandle }
        .onHover { pointerInList=$0 }
        // Files dropped on the list join it at the end.
        .onDrop(of:[UTType.fileURL],isTargeted:$dropTarget) { providers in
            Self.fileURLs(providers) { urls in model.add(urls) };return true
        }
        .overlay { if dropTarget { RoundedRectangle(cornerRadius:10).strokeBorder(.tint,lineWidth:2).padding(4).allowsHitTesting(false) } }
        .onAppear { model.readInfo() }
        .onChange(of:model.search) { text in if !text.isEmpty { model.readInfo() } }
    }
    /// A thin strip on the list's edge: drag it to make the list wider or narrower.
    var resizeHandle:some View {
        Rectangle().fill(Color.primary.opacity(resizing ? 0.25:0.001)).frame(width:6)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global)
                .onChanged { drag in
                    if !resizing { resizing=true;widthAtStart=listWidth }
                    listWidth=min(Self.widest,max(Self.narrowest,widthAtStart+drag.translation.width))
                    clampListWidth()
                }
                .onEnded { _ in resizing=false;UserDefaults.standard.set(Double(listWidth),forKey:"playerListWidth") })
            .help("Drag to resize the list")
    }
    static let narrowest:CGFloat=220,widest:CGFloat=560,settingsWidth:CGFloat=340
    static let adjustNarrowest:CGFloat=470,adjustWidest:CGFloat=600
    private var pointerInPanel:Bool { pointerInList || pointerInSettings || pointerInAdjust }
    /// Adjust sits between the playlist and Settings.
    private var adjustFits:Bool {
        guard model.adjustShown,windowWidth>0 else { return true }
        return windowWidth-2*Self.panelGap-(model.listShown ? listWidth+2*Self.panelGap:0)-(model.settingsShown ? Self.settingsWidth+2*Self.panelGap:0) >= Self.adjustNarrowest
    }
    /// The space between a floating panel and the window's edge, and the room kept free under a panel for the bar.
    static let panelGap:CGFloat=10,panelBottom:CGFloat=104
    /// The picture stays in sight between the two panels: this much at least.
    static let minimumStageWidth:CGFloat=120
    /// Keeps the list from taking so much width that it would reach Settings or cover the whole picture.
    func clampListWidth() {
        guard windowWidth>0 else { return }
        let limit=min(Self.widest,max(Self.narrowest,windowWidth-2*Self.panelGap-(model.adjustShown ? Self.adjustNarrowest+2*Self.panelGap:Self.minimumStageWidth)-(model.settingsShown ? Self.settingsWidth:0)))
        let next=min(limit,max(Self.narrowest,listWidth))
        if next != listWidth { listWidth=next }
    }
    /// When the list and Settings do not both fit side by side, the one opened last stays.
    func makeRoom(keepList:Bool) {
        if model.listShown,model.settingsShown,windowWidth>0,windowWidth-2*Self.panelGap-Self.narrowest-Self.settingsWidth<Self.minimumStageWidth {
            if keepList { model.settingsShown=false } else { model.listShown=false }
        }
        clampListWidth()
    }

    private func dismissSidePanels() -> Bool {
        guard model.listShown || model.settingsShown || model.adjustShown else { return false }
        model.listShown = false
        model.settingsShown = false
        model.adjustShown = false
        return true
    }

    /// Adds photos, videos, music or folders to the end of the list.
    func chooseFiles() {
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
        panel.prompt="Add";panel.message="Choose photos, videos, music or folders to add to the list."
        let done:(NSApplication.ModalResponse)->Void={ response in if response == .OK { model.add(panel.urls) } }
        if let window=NSApp.keyWindow { panel.beginSheetModal(for:window,completionHandler:done) } else { done(panel.runModal()) }
    }
    static func fileURLs(_ providers:[NSItemProvider],_ done:@escaping @MainActor ([URL])->Void) {
        let group=DispatchGroup(),lock=NSLock();var urls:[URL]=[]
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _=provider.loadObject(ofClass:URL.self) { url,_ in if let url { lock.lock();urls.append(url);lock.unlock() };group.leave() }
        }
        group.notify(queue:.main) { MainActor.assumeIsolated { done(urls) } }
    }
    static func filterTitle(_ filter:PlayFilter)->String {
        switch filter { case .all:return "All";case .photos:return "Photos";case .audio:return "Audio";case .videos:return "Videos" }
    }
    /// One speaker button. A click opens a small slider above it. Photos have no sound, so it is not there.
    var volumeControl:some View {
        Button { volumeShown.toggle() } label:{
            Image(systemName:speakerSymbol).font(.system(size:15,weight:.semibold)).frame(width:36,height:28)
        }.help("Volume").accessibilityLabel("Volume")
            .popover(isPresented:$volumeShown,arrowEdge:.top) {
                VStack(spacing:10) {
                    Text(verbatim:"\(Int((model.muted ? 0:model.volume)*100))%").font(.system(size:11,weight:.medium).monospacedDigit()).foregroundStyle(.secondary)
                    VerticalSlider(value:Binding(get:{ Double(model.muted ? 0:min(1,model.volume)) },set:{ model.volume=Float($0);if model.muted,$0>0 { model.muted=false } }))
                        .frame(width:24,height:130).accessibilityLabel("Volume")
                    Button { model.muted.toggle() } label:{ Image(systemName:model.muted ? "speaker.slash.fill":"speaker.fill").frame(width:24,height:20) }
                        .buttonStyle(.plain).help(model.muted ? "Sound on":"Mute")
                }.padding(.vertical,12).padding(.horizontal,10)
            }
    }
    var speakerSymbol:String {
        if model.muted || model.volume<0.01 { return "speaker.slash.fill" }
        return model.volume<0.34 ? "speaker.wave.1.fill":model.volume<0.67 ? "speaker.wave.2.fill":"speaker.wave.3.fill"
    }
    func toggle(_ symbol:String,on:Bool,help:String,action:@escaping ()->Void)->some View {
        // The change runs after the click, in its own animation. Inside the click's own update the button
        // would jump to its new place at once while the bar still slides there.
        Button { DispatchQueue.main.async { withAnimation(.easeOut(duration:0.18)) { action() } } } label:{
            Image(systemName:symbol).font(.system(size:16,weight:.semibold)).frame(width:36,height:32)
        }
            .buttonStyle(PlayerButtonStyle(on:on)).help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected:[])
    }
    /// A soft round arrow at the side of a song view.
    func viewArrow(_ symbol:String,help:String,action:@escaping ()->Void)->some View {
        Button { action();showArrows() } label:{
            Image(systemName:symbol).font(.system(size:20,weight:.light)).foregroundStyle(.primary.opacity(0.75))
                .frame(width:46,height:46).background(Color.black.opacity(0.46),in:Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
            .onHover { inside in overArrow=inside;if !inside { showArrows() } }
    }
    /// Shows the arrows (only for a song) and hides them again 2.5 seconds after the mouse stops.
    func showArrows() {
        guard model.item?.kind == .audio else { return }
        if !arrowsShown { withAnimation(.easeOut(duration:0.3)) { arrowsShown=true } }
        arrowTask?.cancel()
        arrowTask=Task {
            try? await Task.sleep(nanoseconds:2_500_000_000)
            guard !Task.isCancelled,!overArrow else { return }
            withAnimation(.easeInOut(duration:0.8)) { arrowsShown=false }
        }
    }
    func hideArrows() {
        arrowTask?.cancel();arrowTask=nil;overArrow=false
        if arrowsShown { withAnimation(.easeInOut(duration:0.5)) { arrowsShown=false } }
    }
    /// The height of the bottom strip that shows the bar: the bar itself and some room above it.
    static let barZone:CGFloat=120
    /// A new window shows the bar for a moment, so people know where it is. Then it hides as usual.
    func introduceBar() {
        updateBar()
        guard !controlsShown else { return }
        controlsShown=true
        hideTask=Task {
            try? await Task.sleep(nanoseconds:2_500_000_000)
            guard !Task.isCancelled else { return }
            hideTask=nil;controlsShown=false
        }
    }
    /// Shows the bar at once when the pointer is near it, on it, or the volume is open. Otherwise it fades
    /// a moment after the pointer leaves. Keys and the scroll wheel do not show it.
    func updateBar() {
        if PlayerProbe.active || nearBar || overControls || volumeShown {
            hideTask?.cancel();hideTask=nil;controlsShown=true;return
        }
        guard controlsShown,hideTask == nil else { return }
        hideTask=Task {
            try? await Task.sleep(nanoseconds:350_000_000)
            // Not while a button or the time slider is held down.
            while !Task.isCancelled,NSEvent.pressedMouseButtons != 0 { try? await Task.sleep(nanoseconds:150_000_000) }
            guard !Task.isCancelled else { return }
            hideTask=nil;controlsShown=false
        }
    }
    /// Pinch, ⌘ or ⌥ + scroll: zoom at the pointer. Scrolling a zoomed picture moves it.
    func zoomEvent(_ event:NSEvent,anchor:CGPoint)->Bool {
        guard model.canZoom,!pointerInPanel else { return false }
        switch event.type {
        case .magnify:
            model.zoom(by:1+event.magnification,at:anchor,animated:false);return true
        case .scrollWheel:
            let precise=event.hasPreciseScrollingDeltas
            if !event.modifierFlags.intersection([.command,.option]).isEmpty {
                let dy=event.scrollingDeltaY
                guard dy != 0 else { return true }
                // A trackpad zooms smoothly with the fingers; a mouse wheel glides one step per notch.
                model.zoom(by:precise ? exp(dy*0.01):(dy>0 ? 1.15:1/1.15),at:anchor,animated:!precise);return true
            }
            guard model.zoom.scale>1 else { return false }
            let factor:CGFloat=precise ? 1:12
            model.pan(by:CGSize(width:event.scrollingDeltaX*factor,height:event.scrollingDeltaY*factor));return true
        default: return false
        }
    }
    func handle(_ key:PlayerKeys.Key)->Bool {
        switch key {
        case .zoomIn: model.zoomStep(1)
        case .zoomOut: model.zoomStep(-1)
        case .zoomReset: model.resetZoom()
        case .next: model.next()
        case .previous: model.previous()
        case .play: model.togglePlay()
        case .forward: model.jump(forward:true)
        case .back: model.jump(forward:false)
        case .fullScreen: NSApp.keyWindow?.toggleFullScreen(nil)
        case .adjust:
            guard model.canZoom || model.adjustShown else { return false }
            model.adjustShown.toggle()
        case .rotateRight,.rotateLeft:
            guard model.canZoom else { return false }
            model.rotate(clockwise:key == .rotateRight)
        case .colours:
            guard model.item?.kind == .audio else { return false }
            model.nextColours()
        case .close:
            // Esc steps back one level and never closes the player: full screen, then the volume, Adjust, Settings, then the list.
            if let window=NSApp.keyWindow,window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            else if volumeShown { volumeShown=false }
            else if model.adjustShown { model.adjustShown=false }
            else if model.settingsShown { model.settingsShown=false }
            else if model.listShown { model.listShown=false }
            else { return false }
        }
        return true
    }
}

/// The time row observes only the clock, so a playback tick does not rebuild the window or the playlist.
struct PlaybackTimeRow:View {
    @ObservedObject var clock:PlaybackClock
    let duration:Double
    let labelColor:Color
    let seek:(Double)->Void
    /// The right side shows the length, or the time left after a click. It is remembered.
    @AppStorage("playerTimeLeft") private var timeLeft=false
    var body:some View {
        HStack(spacing:10) {
            Text(verbatim:clockText(clock.time)).foregroundStyle(labelColor.opacity(0.8)).frame(minWidth:46,alignment:.trailing)
            Slider(value:Binding(get:{ min(clock.time,duration) },set:seek),in:0...max(0.1,duration)).controlSize(.regular)
            Button { timeLeft.toggle() } label:{
                Text(verbatim:timeLeft ? "−"+clockText(duration-clock.time):clockText(duration)).foregroundStyle(labelColor.opacity(0.8))
                    .frame(minWidth:46,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(timeLeft ? "Time left. Click for the length.":"Length. Click for the time left.")
        }.font(.system(size:12,weight:.semibold).monospacedDigit()).frame(height:22).padding(.horizontal,6)
    }
    func clockText(_ seconds:Double)->String {
        let s=Int(max(0,seconds))
        return s >= 3600 ? String(format:"%d:%02d:%02d",s/3600,s%3600/60,s%60):String(format:"%d:%02d",s/60,s%60)
    }
}

/// The play button observes only the clock, so its icon can change without rebuilding the window.
struct PlayPauseButton:View {
    @ObservedObject var clock:PlaybackClock
    let enabled:Bool
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:clock.playing ? "pause.fill":"play.fill").font(.system(size:18)).frame(width:36,height:28)
        }.help("Play or pause (Space)").disabled(!enabled)
    }
}

/// A small picture of a playlist item: the file's own thumbnail, or a sign for its kind.
struct PlaylistThumbnail:View {
    let url:URL
    let kind:PlayItem.Kind
    @State private var thumbnail:NSImage?
    /// QuickLook thumbnails are small; keep the recent ones so scrolling back does not rebuild them.
    private static let cache:NSCache<NSURL,NSImage>={
        let cache=NSCache<NSURL,NSImage>()
        cache.countLimit=300
        cache.totalCostLimit=64*1024*1024
        return cache
    }()
    var body:some View {
        ZStack {
            Color.primary.opacity(0.08)
            if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFill().allowsHitTesting(false) }
            else { Image(systemName:kind == .photo ? "photo":kind == .video ? "film":"music.note").font(.system(size:12)).foregroundStyle(.secondary) }
        }.clipped().task(id:url) {
            if let cached=Self.cache.object(forKey:url as NSURL) {
                if !Task.isCancelled { thumbnail=cached }
                return
            }
            let request=QLThumbnailGenerator.Request(fileAt:url,size:CGSize(width:88,height:64),scale:2,representationTypes:.thumbnail)
            guard let result=try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request),!Task.isCancelled else { return }
            let image=result.nsImage
            let rep=image.representations.first
            let cost=(rep?.pixelsWide ?? 0)*(rep?.pixelsHigh ?? 0)*4
            Self.cache.setObject(image,forKey:url as NSURL,cost:cost)
            thumbnail=image
        }
    }
}

/// The loading spinner. It shows only when loading takes a moment, so a quick change of item does not flash it.
struct DelayedSpinner:View {
    @State private var shown=false
    var body:some View {
        ProgressView().controlSize(.large).opacity(shown ? 1:0)
            .task {
                try? await Task.sleep(nanoseconds:250_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration:0.15)) { shown=true }
            }
    }
}

/// A photo fitted to the window. A GIF keeps moving. A new photo fades in over the last one.
struct AnimatedImageView:NSViewRepresentable {
    let image:NSImage
    var zoom=ZoomTransform()
    var look=Look()
    /// The photo came in with a swipe and is already on screen, so it does not fade in.
    var landed=false
    /// The image view sits in a container whose layer does the zoom, so a GIF keeps moving while zoomed.
    final class Container:NSView {
        let imageView=NSImageView()
        var zoom=ZoomTransform() { didSet { if oldValue != zoom { zoom.apply(to:layer,bounds:bounds,flip:look.flip) } } }
        var look=Look() {
            didSet {
                guard oldValue != look else { return }
                let filters=look.filters
                if !filters.isEmpty { layerUsesCoreImageFilters=true }
                contentFilters=filters
                if oldValue.turns != look.turns { needsLayout=true }
                if oldValue.flip != look.flip { applyZoom() }
            }
        }
        /// A sideways photo gets a frame with the sides swapped, so it fits the window after the turn.
        private func place() {
            let size=look.sideways ? CGSize(width:bounds.height,height:bounds.width):bounds.size
            imageView.frameCenterRotation=0
            imageView.frame=CGRect(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2,width:size.width,height:size.height)
            imageView.frameCenterRotation = -CGFloat(look.turns)*90
        }
        private func applyZoom() { var still=zoom;still.animated=false;still.apply(to:layer,bounds:bounds,flip:look.flip) }
        override init(frame:NSRect) {
            super.init(frame:frame);wantsLayer=true;layer?.masksToBounds=true
            imageView.wantsLayer=true;imageView.imageScaling = .scaleProportionallyUpOrDown;imageView.animates=true;imageView.frame=bounds
            addSubview(imageView)
        }
        required init?(coder:NSCoder) { fatalError() }
        override func layout() { super.layout();place();applyZoom() }
        override func hitTest(_ point:NSPoint)->NSView? { nil }
    }
    func makeNSView(context:Context)->Container {
        let view=Container();view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal);view.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        view.imageView.image=image;view.look=look;OpenTiming.mark("picture");return view
    }
    func updateNSView(_ view:Container,context:Context) {
        if view.imageView.image !== image {
            // A short cross-fade. The pixels are the same; only the change between photos is softer.
            if !landed {
                let fade=CATransition();fade.type = .fade;fade.duration=0.16;fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
                view.imageView.layer?.add(fade,forKey:"fade")
            }
            view.imageView.image=image
        }
        view.look=look
        view.zoom=zoom
    }
}

/// Zoom and pan as a layer transform. The scale is about the middle of the view; the offset is in points, y down.
struct ZoomTransform:Equatable {
    static let maximum:CGFloat=16
    var scale:CGFloat=1
    var offset=CGSize.zero
    var animated=false
    /// Keeps the picture covering the view: it cannot be pushed past its edges.
    mutating func clamp(to size:CGSize) {
        let x=max(0,(scale-1)*size.width/2),y=max(0,(scale-1)*size.height/2)
        offset=CGSize(width:min(x,max(-x,offset.width)),height:min(y,max(-y,offset.height)))
        if scale <= 1.0001 { scale=1;offset = .zero }
    }
    func matrix(bounds:CGRect,anchorPoint:CGPoint,flipped:Bool,mirror:Bool=false)->CATransform3D {
        let a=CGPoint(x:anchorPoint.x*bounds.width,y:anchorPoint.y*bounds.height)
        let d=CGPoint(x:bounds.midX-a.x,y:bounds.midY-a.y)
        var m=CATransform3DMakeTranslation(d.x+offset.width,d.y+(flipped ? offset.height:-offset.height),0)
        m=CATransform3DScale(m,mirror ? -scale:scale,scale,1);return CATransform3DTranslate(m,-d.x,-d.y,0)
    }
    /// A view's own layer ignores implicit animation, so a glide is an explicit animation.
    func apply(to layer:CALayer?,bounds:CGRect,flip:Bool=false) {
        guard let layer else { return }
        let target=matrix(bounds:bounds,anchorPoint:layer.anchorPoint,flipped:layer.isGeometryFlipped,mirror:flip)
        CATransaction.begin();CATransaction.setDisableActions(true)
        if animated {
            let glide=CABasicAnimation(keyPath:"sublayerTransform")
            glide.fromValue=NSValue(caTransform3D:layer.presentation()?.sublayerTransform ?? layer.sublayerTransform)
            glide.toValue=NSValue(caTransform3D:target);glide.duration=0.22;glide.timingFunction=CAMediaTimingFunction(name:.easeOut)
            layer.add(glide,forKey:"zoom")
        } else { layer.removeAnimation(forKey:"zoom") }
        layer.sublayerTransform=target
        CATransaction.commit()
    }
}

/// The player's keys and the mouse wheel. →: next. ←: previous. Scroll up or down: volume.
/// On a trackpad, a two-finger swipe to the left shows the next item and to the right the previous one.
/// Space: play or pause. ↑ ↓: jump forward or back. F: full screen. Esc: leave full screen or close.
struct PlayerKeys:NSViewRepresentable {
    enum Key { case next,previous,play,forward,back,fullScreen,close,zoomIn,zoomOut,zoomReset,colours,adjust,rotateRight,rotateLeft }
    /// A sideways two-finger swipe: the fingers' movement, then their speed (points a second) when they leave.
    enum Swipe { case move(CGFloat),end(CGFloat) }
    let onKey:(Key)->Bool
    /// Pinch and scroll events for zooming, with the pointer in window points (top-left origin).
    var onZoomEvent:(NSEvent,CGPoint)->Bool = { _,_ in false }
    /// Next (1) or previous (-1): a sideways swipe on a trackpad, or a sideways mouse wheel.
    var onScroll:(Int)->Bool = { _ in false }
    /// Follows the fingers. When it returns false, the swipe counts as one step (see onScroll).
    var onSwipe:(Swipe)->Bool = { _ in false }
    /// A change of volume from up and down scrolling.
    var onVolume:(Float)->Bool = { _ in false }
    final class KeyView:NSView {
        var onKey:((Key)->Bool)?
        var onZoomEvent:((NSEvent,CGPoint)->Bool)?
        var onScroll:((Int)->Bool)?
        var onVolume:((Float)->Bool)?
        var onSwipe:((Swipe)->Bool)?
        private var swipeSpeed=0.0,swipeTime=0.0
        private func anchor(_ event:NSEvent,in window:NSWindow)->CGPoint {
            let height=window.contentView?.bounds.height ?? 0
            return CGPoint(x:event.locationInWindow.x,y:height-event.locationInWindow.y)
        }
        private var monitors:[Any]=[]
        private var stepper=ScrollStepper(pointsPerStep:60,minimumInterval:0.25)
        /// Sideways two-finger swipes on a trackpad (up and down are for the volume): fingers left for the next item, right for the previous one.
        private var swipe=SwipeStepper()
        override func hitTest(_ point:NSPoint)->NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            monitors.forEach(NSEvent.removeMonitor);monitors=[]
            guard window != nil else { return }
            if let keys=NSEvent.addLocalMonitorForEvents(matching:.keyDown,handler:{ [weak self] event in
                guard let self,let window=self.window,event.window === window,window.isKeyWindow else { return event }
                // In the search field, ⌘⌫ and ⌘ + an arrow edit the text. The menu would take them first
                // (it takes a key even for a greyed-out item), so they go straight to the field.
                if let field=window.firstResponder as? NSTextView,event.modifierFlags.contains(.command),
                   event.modifierFlags.intersection([.control]).isEmpty,[51,117,123,124,125,126].contains(event.keyCode) {
                    field.keyDown(with:event);return nil
                }
                // + − 0 (also with ⌘, and on the keypad) zoom in, out, and back to the whole picture.
                if !(window.firstResponder is NSTextView),event.modifierFlags.intersection([.control,.option]).isEmpty {
                    let zoomKey:Key?
                    switch event.keyCode { case 24,69:zoomKey = .zoomIn;case 27,78:zoomKey = .zoomOut;case 29,82:zoomKey = .zoomReset;default:zoomKey=nil }
                    if let zoomKey,self.onKey?(zoomKey) == true { return nil }
                }
                guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty else { return event }
                // While the search field has the cursor, keys type. Esc leaves the field.
                if window.firstResponder is NSTextView {
                    if event.keyCode == 53 { window.makeFirstResponder(nil);return nil }
                    return event
                }
                let key:Key?
                switch event.keyCode {
                case 124: key = .next
                case 123: key = .previous
                case 126: key = .forward
                case 125: key = .back
                case 49: key = .play
                case 3: key = .fullScreen
                case 8: key = .colours
                case 0: key = .adjust
                case 15: key = event.modifierFlags.contains(.shift) ? .rotateLeft:.rotateRight
                case 53: key = .close
                default: key=nil
                }
                guard let key else { return event }
                // A held key must not toggle play or full screen again, or load every item in a second.
                if event.isARepeat {
                    switch key {
                    case .next,.previous,.play,.fullScreen,.close,.adjust,.rotateRight,.rotateLeft: return nil
                    default: break
                    }
                }
                guard self.onKey?(key) == true else { return event }
                return nil
            }) { monitors.append(keys) }
            if let pinch=NSEvent.addLocalMonitorForEvents(matching:.magnify,handler:{ [weak self] event in
                guard let self,let window=self.window,event.window === window else { return event }
                return self.onZoomEvent?(event,self.anchor(event,in:window)) == true ? nil:event
            }) { monitors.append(pinch) }
            if let wheel=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel,handler:{ [weak self] event in
                guard let self,let window=self.window,event.window === window else { return event }
                if self.onZoomEvent?(event,self.anchor(event,in:window)) == true { self.stepper.reset();self.swipe.begin();return nil }
                let precise=event.hasPreciseScrollingDeltas,momentum = !event.momentumPhase.isEmpty
                if precise {
                    // A trackpad: each touch starts a new swipe, which goes sideways or up and down.
                    if event.phase.contains(.began) || event.phase.contains(.mayBegin) { self.swipe.begin();self.swipeSpeed=0;self.swipeTime=event.timestamp }
                    if self.swipe.axis == .horizontal && momentum { return event }
                    if !momentum && !event.phase.isEmpty {
                        // The fingers' own direction: with natural scrolling the delta follows the fingers.
                        let dx=Double(event.scrollingDeltaX),fingerDX=event.isDirectionInvertedFromDevice ? dx:-dx
                        let side=self.swipe.step(fingerDX:fingerDX,dy:Double(event.scrollingDeltaY))
                        if self.swipe.axis == .horizontal {
                            let elapsed=event.timestamp-self.swipeTime
                            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                                // Fingers that rested before they left have no speed.
                                let speed=event.phase.contains(.cancelled) || elapsed>0.08 ? 0:self.swipeSpeed
                                if self.onSwipe?(.end(CGFloat(speed))) == true { return nil }
                            } else if self.onSwipe?(.move(CGFloat(fingerDX))) == true {
                                if elapsed>0 { self.swipeSpeed=self.swipeSpeed*0.4+fingerDX/elapsed*0.6;self.swipeTime=event.timestamp }
                                return nil
                            }
                            guard side != 0 else { return event }
                            return self.onScroll?(side) == true ? nil:event
                        }
                    }
                } else if abs(event.scrollingDeltaX)>abs(event.scrollingDeltaY) {
                    // A mouse with a sideways wheel or tilt: one item per notch.
                    let step=self.stepper.step(deltaY:Double(event.scrollingDeltaX),precise:false,momentum:momentum,time:event.timestamp)
                    guard step != 0 else { return event }
                    return self.onScroll?(step) == true ? nil:event
                }
                // Up and down change the volume: fingers (or the wheel) up for louder, down for softer.
                // With natural scrolling the delta is the reverse of the fingers' direction.
                let dy=Double(event.scrollingDeltaY),up=event.isDirectionInvertedFromDevice ? -dy:dy
                guard up != 0,!momentum else { return event }
                let amount:Float
                if precise {
                    // A trackpad changes it smoothly: about 2.5 cm of finger travel goes from silent to full.
                    guard self.swipe.axis == .vertical || event.phase.isEmpty else { return event }
                    amount=Float(up*0.004)
                } else {
                    amount=up>0 ? 0.05:-0.05 // A mouse wheel: 5 % a notch.
                }
                return self.onVolume?(amount) == true ? nil:event
            }) { monitors.append(wheel) }
        }
        deinit { monitors.forEach(NSEvent.removeMonitor) }
    }
    func makeNSView(context:Context)->KeyView { let view=KeyView();view.onKey=onKey;view.onZoomEvent=onZoomEvent;view.onScroll=onScroll;view.onVolume=onVolume;view.onSwipe=onSwipe;return view }
    func updateNSView(_ view:KeyView,context:Context) { view.onKey=onKey;view.onZoomEvent=onZoomEvent;view.onScroll=onScroll;view.onVolume=onVolume;view.onSwipe=onSwipe }
}

/// The details of one playlist file.
struct ItemInfo:Sendable {
    var title:String?
    var artist:String?
    var album:String?
    var duration:Double?
    var pixels:(width:Int,height:Int)?
    var bytes:Int64?
    static func read(_ item:PlayItem) async -> ItemInfo {
        var info=ItemInfo()
        info.bytes=(try? item.url.resourceValues(forKeys:[.fileSizeKey]).fileSize).map(Int64.init)
        if item.kind == .photo {
            if let source=CGImageSourceCreateWithURL(item.url as CFURL,nil),
               let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
               let width=properties[kCGImagePropertyPixelWidth] as? Int,let height=properties[kCGImagePropertyPixelHeight] as? Int {
                let turned=((properties[kCGImagePropertyOrientation] as? Int) ?? 1)>4
                info.pixels=turned ? (height,width):(width,height)
            }
            return info
        }
        let asset=AVURLAsset(url:item.url)
        if let time=try? await asset.load(.duration),time.seconds.isFinite { info.duration=time.seconds }
        if let metadata=try? await asset.load(.commonMetadata) {
            for entry in metadata {
                guard let value=try? await entry.load(.stringValue) else { continue }
                let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                switch entry.commonKey {
                case .commonKeyTitle?: info.title=text
                case .commonKeyArtist?: info.artist=text
                case .commonKeyAlbumName?: info.album=text
                default: break
                }
            }
        }
        return info
    }
}

/// Puts a small button after the search field.
struct TrailingButton:ViewModifier {
    let symbol:String
    let help:String
    let action:()->Void
    func body(content:Content)->some View {
        HStack(spacing:8) {
            content
            Button(action:action) {
                Image(systemName:symbol).font(.system(size:12,weight:.semibold)).frame(width:28,height:28).foregroundStyle(.primary.opacity(0.75))
                    .background(Color.primary.opacity(0.07),in:Circle())
            }.buttonStyle(.plain).help(help).accessibilityLabel(help)
        }
    }
}

/// One row of the playlist: thumbnail and title. Resting the pointer on it shows the details;
/// a × button on the right takes it out of the list (the file stays).
struct PlaylistRow:View {
    @ObservedObject var model:PlayerModel
    let index:Int
    var onAdd:()->Void={}
    @State private var hovering=false
    @State private var helpText=""
    var body:some View {
        // A removed item can be drawn once more before the list updates.
        if model.navigator.items.indices.contains(index) { row(model.navigator.items[index]) }
    }
    func row(_ entry:PlayItem)->some View {
        let current=model.navigator.current == index
        return Button { NSApp.keyWindow?.makeFirstResponder(nil);model.jump(to:index) } label:{
            HStack(spacing:10) {
                PlaylistThumbnail(url:entry.url,kind:entry.kind).frame(width:44,height:32).clipShape(RoundedRectangle(cornerRadius:5))
                Text(verbatim:model.title(index)).font(.system(size:12,weight:current ? .semibold:.regular)).lineLimit(1)
                Spacer(minLength:0)
                if hovering {
                    Button { model.remove([index]) } label:{ Image(systemName:"xmark").font(.system(size:10,weight:.bold)).frame(width:20,height:20).foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("Remove from the list (the file stays)")
                } else if current {
                    Image(systemName:entry.kind == .photo ? "eye.fill":"speaker.wave.2.fill").font(.system(size:10)).foregroundStyle(.tint)
                }
            }.padding(.horizontal,10).padding(.vertical,5)
                .background(current ? AnyShapeStyle(.tint.opacity(0.18)):hovering ? AnyShapeStyle(Color.primary.opacity(0.05)):AnyShapeStyle(Color.clear),in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help(helpText)
            .onAppear { model.requestInfo(for:index) }
            .onHover { inside in
                hovering=inside
                if inside { helpText=model.details(index) }
            }
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                Button("Remove from the List") { model.remove([index]) }
                Button("Move to Trash") { model.moveToTrash(index) }
                Divider()
                Button("Add Files…") { onAdd() }
            }
    }
}

/// A vertical level slider (AppKit), for the volume pop-up.
struct VerticalSlider:NSViewRepresentable {
    @Binding var value:Double
    func makeNSView(context:Context)->NSSlider {
        let slider=NSSlider(value:value,minValue:0,maxValue:1,target:context.coordinator,action:#selector(Coordinator.changed(_:)))
        slider.isVertical=true;slider.isContinuous=true;slider.controlSize = .small;return slider
    }
    func updateNSView(_ slider:NSSlider,context:Context) { context.coordinator.value=$value;if abs(slider.doubleValue-value)>0.001 { slider.doubleValue=value } }
    func makeCoordinator()->Coordinator { Coordinator(value:$value) }
    final class Coordinator:NSObject {
        var value:Binding<Double>
        init(value:Binding<Double>) { self.value=value }
        @objc func changed(_ sender:NSSlider) { value.wrappedValue=sender.doubleValue }
    }
}

/// The player's buttons: the whole frame is clickable, a soft circle shows on hover, and they dip when pressed.
struct PlayerButtonStyle:ButtonStyle {
    var on=false
    func makeBody(configuration:Configuration)->some View { PlayerButtonLook(configuration:configuration,on:on) }
    struct PlayerButtonLook:View {
        let configuration:Configuration
        let on:Bool
        @State private var hovering=false
        @Environment(\.isEnabled) private var enabled
        var body:some View {
            configuration.label
                .foregroundStyle(on ? AnyShapeStyle(.tint):AnyShapeStyle(Color.primary.opacity(enabled ? 0.92:0.3)))
                .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.18:hovering && enabled ? 0.1:on ? 0.08:0)).padding(2))
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.92:1)
                // Only the highlight fades. An animation on the whole button would also catch its move when a
                // panel opens under the pointer, and the button would lag behind the bar.
                .onHover { inside in withAnimation(.easeOut(duration:0.12)) { hovering=inside } }
        }
    }
}

/// Clear glass for the control bar: the picture shows through, softly blurred, with a bright edge and no grey film.
/// On macOS 26 and later this is the system's own glass; before, a thin blur with a light sheen.
struct ClearGlass:ViewModifier {
    let radius:CGFloat
    var backing:Color = .clear
    @Environment(\.colorScheme) private var scheme
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        if #available(macOS 26.0,*) {
            content.background(backing,in:shape).glassEffect(.regular,in:shape)
        } else {
            content
                .background {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(backing))
                        .overlay(shape.fill(LinearGradient(colors:[.white.opacity(scheme == .dark ? 0.08:0.30),.white.opacity(scheme == .dark ? 0.02:0.08)],startPoint:.top,endPoint:.bottom)))
                }
                .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(scheme == .dark ? 0.28:0.70),.white.opacity(0.08)],startPoint:.top,endPoint:.bottom),lineWidth:0.75))
                .shadow(color:.black.opacity(0.16),radius:18,y:6)
        }
    }
}

/// An opaque card that follows the selected appearance independently of the picture behind it.
struct SidePanelSurface:ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(PanelAppearance.key) private var appearance=PanelAppearance.system

    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:16,style:.continuous)
        let surface:Color
        let panelScheme:ColorScheme
        switch appearance {
        case .system:
            surface=Color(nsColor:.windowBackgroundColor)
            panelScheme=scheme
        case .white:
            surface = .white
            panelScheme = .light
        case .black:
            surface = .black
            panelScheme = .dark
        }
        return content
            .background(surface,in:shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(panelScheme == .dark ? .white.opacity(0.17):.black.opacity(0.10),lineWidth:1))
            .shadow(color:.black.opacity(0.19),radius:18,y:7)
            .environment(\.colorScheme,panelScheme)
    }
}
