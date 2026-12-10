import Foundation
import UniformTypeIdentifiers

/// One file in the player, with the kind of view it opens in.
public struct PlayItem:Sendable,Equatable {
    public enum Kind:String,Sendable { case photo,video,audio }
    public let url:URL
    public let kind:Kind
    public init(url:URL,kind:Kind) { self.url=url;self.kind=kind }
}

extension PlayItem.Kind {
    /// The kind of a file from its name. A GIF is a photo: it moves in the photo view.
    /// Some types here (MKV, WebM, Ogg) are known media that macOS may not play; the player says so.
    public static func detect(_ url:URL)->PlayItem.Kind? {
        let ext=url.pathExtension.lowercased()
        if ["jpg","jpeg","png","webp","heic","heif","tif","tiff","avif","bmp","gif","svg"].contains(ext) { return .photo }
        if ["mp4","mov","m4v","3gp","mkv","webm","avi","wmv"].contains(ext) { return .video }
        if ["mp3","m4a","m4b","aac","wav","aiff","aif","flac","caf","ogg","opus","wma"].contains(ext) { return .audio }
        guard !ext.isEmpty,let type=UTType(filenameExtension:ext) else { return nil }
        if type.conforms(to:.image) { return .photo }
        if type.conforms(to:.movie) { return .video }
        if type.conforms(to:.audio) { return .audio }
        return nil
    }
}

/// Which items the arrows visit.
public enum PlayFilter:String,Sendable,CaseIterable {
    case all,photos,audio,videos
    public func allows(_ kind:PlayItem.Kind)->Bool {
        switch self { case .all:return true;case .photos:return kind == .photo;case .audio:return kind == .audio;case .videos:return kind == .video }
    }
}

/// The playlist search: every word must appear in one of the fields (the name, the folders, the tags).
/// Case and accents do not matter, so "istanbul" finds "İstanbul".
public enum PlaySearch {
    public static func fold(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX")).replacingOccurrences(of:"ı",with:"i")
    }
    /// The words of a search, folded once. A list can then check many items without folding the query again.
    public static func words(_ query:String)->[Substring] {
        fold(query).split(whereSeparator:{ $0.isWhitespace })
    }
    public static func matches(_ words:[Substring],_ fields:[String])->Bool {
        guard !words.isEmpty else { return true }
        return matches(words,folded:fold(fields.joined(separator:" ")))
    }
    /// The same check when the fields are already folded and joined.
    public static func matches(_ words:[Substring],folded:String)->Bool {
        guard !words.isEmpty else { return true }
        return words.allSatisfy { folded.contains($0) }
    }
    public static func matches(_ query:String,_ fields:[String])->Bool {
        matches(words(query),fields)
    }
    /// The file name with its type, and the two folders above it.
    public static func pathFields(_ url:URL)->[String] {
        let folders=url.deletingLastPathComponent().pathComponents.suffix(2)
        return [url.lastPathComponent]+folders
    }
}

public enum MediaPlaylist {
    /// Media files in the order given. A folder adds the media inside it (and its subfolders), sorted by name.
    /// Other files are left out. The video half of an iPhone Live Photo is left out when its photo is there.
    /// A very large folder is read up to twice `limit` files, then sorted, so the scan stays bounded.
    public static func items(from urls:[URL],limit:Int=5000)->[PlayItem] {
        guard limit>0 else { return [] }
        let cap=limit*2
        var files:[URL]=[]
        for url in urls {
            if (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true,!["rtfd","pages"].contains(url.pathExtension.lowercased()) {
                guard files.count<cap else { break }
                let remaining=cap-files.count
                var found:[URL]=[]
                if let enumerator=FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) {
                    while let next=enumerator.nextObject() {
                        guard let file=next as? URL else { continue }
                        guard (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { continue }
                        found.append(file)
                        if found.count>=remaining { break }
                    }
                }
                files += found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else { files.append(url) }
            if files.count>=cap { break }
        }
        return Array(media(files).prefix(limit))
    }
    /// A single file opens with the media beside it: the files in the same folder (not in the folders
    /// above or inside it), sorted by name. `start` is the place of the opened file. Nil when the file
    /// is not media or is not in the list (a hidden file, or the video half of a Live Photo): it then opens alone.
    public static func folder(around file:URL,limit:Int=5000)->(items:[PlayItem],start:Int)? {
        guard limit>0,PlayItem.Kind.detect(file) != nil else { return nil }
        let found=(try? FileManager.default.contentsOfDirectory(at:file.deletingLastPathComponent(),includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants,.skipsSubdirectoryDescendants])) ?? []
        let files=found.filter { (try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        // Most often the listed path is the same as the opened one. Resolving links is slower, so it is the fallback.
        let plain=file.standardizedFileURL.path
        let target=file.resolvingSymlinksInPath().path
        guard let fileIndex=files.firstIndex(where:{ $0.standardizedFileURL.path == plain }) ?? files.firstIndex(where:{ $0.resolvingSymlinksInPath().path == target }) else { return nil }
        let opened=files[fileIndex].path
        // A very full folder: build only the part around the opened file.
        let window=max(limit*2,limit+2)
        let low=max(0,min(fileIndex-window/2,max(0,files.count-window)))
        let high=min(files.count,low+window)
        let items=media(Array(files[low..<high]))
        guard let index=items.firstIndex(where:{ $0.url.path == opened }) else { return nil }
        guard items.count>limit else { return (items,index) }
        let start=max(0,min(index-limit/2,items.count-limit))
        return (Array(items[start..<start+limit]),index-start)
    }
    /// The media files, in the same order. The video half of an iPhone Live Photo is left out when its photo is there.
    static func media(_ files:[URL])->[PlayItem] {
        var items=files.compactMap { url in PlayItem.Kind.detect(url).map { PlayItem(url:url,kind:$0) } }
        let photos=Set(items.filter { $0.kind == .photo }.map { $0.url.deletingPathExtension().path.lowercased() })
        items.removeAll { $0.kind == .video && $0.url.pathExtension.lowercased() == "mov" && photos.contains($0.url.deletingPathExtension().path.lowercased()) }
        return items
    }
    public static func containsMedia(_ urls:[URL])->Bool {
        urls.contains { url in
            if (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true { return true }
            return PlayItem.Kind.detect(url) != nil
        }
    }
}

/// The arrows. In order, → goes to the next item and ← to the previous one. With Shuffle, → goes to a
/// random item not shown yet in this round, and ← walks back along the items actually shown; → then
/// follows the same path forward again before it picks new ones. Repeat wraps around (in order) or starts
/// a new round (shuffle); without it the arrows stop at the end.
public struct PlayNavigator:Sendable {
    public private(set) var items:[PlayItem]
    public private(set) var filter:PlayFilter = .all
    public private(set) var shuffle=false
    public var repeats=true
    public private(set) var current:Int?
    private var history:[Int]=[]
    private var position=0
    private var seen=Set<Int>()
    private var random:@Sendable (Int)->Int

    public init(items:[PlayItem],filter:PlayFilter = .all,shuffle:Bool=false,repeats:Bool=true,random:@escaping @Sendable (Int)->Int={ Int.random(in:0..<max(1,$0)) }) {
        self.items=items;self.filter=filter;self.shuffle=shuffle;self.repeats=repeats;self.random=random
        if visible.isEmpty { self.filter = .all }
        current=shuffle ? pickUnseen():visible.first
        restartHistory()
    }
    public var visible:[Int] { items.indices.filter { filter.allows(items[$0].kind) } }
    /// The filter choices worth showing: All plus each kind that is there. None when there is only one kind.
    public var filters:[PlayFilter] {
        let kinds=Set(items.map(\.kind))
        guard kinds.count>1 else { return [] }
        return [.all]+[PlayFilter.photos,.audio,.videos].filter { filter in kinds.contains { filter.allows($0) } }
    }
    public var item:PlayItem? { current.map { items[$0] } }
    /// The place of the current item among the visible ones, from 1, and their count.
    public var place:(index:Int,count:Int) {
        let list=visible
        guard let current,let at=list.firstIndex(of:current) else { return (0,list.count) }
        return (at+1,list.count)
    }

    @discardableResult public mutating func next()->Bool {
        let list=visible
        guard let current,!list.isEmpty else { return false }
        if shuffle {
            if position<history.count-1 { position+=1;self.current=history[position];return true }
            if seen.count >= list.count { guard repeats,list.count>1 else { return false };seen=[current] }
            guard let pick=pickUnseen() else { return false }
            history.append(pick);position=history.count-1;seen.insert(pick);self.current=pick;return true
        }
        if let after=list.first(where:{ $0>current }) { self.current=after;return true }
        guard repeats,let first=list.first,first != current else { return false }
        self.current=first;return true
    }
    @discardableResult public mutating func previous()->Bool {
        let list=visible
        guard let current,!list.isEmpty else { return false }
        if shuffle {
            guard position>0 else { return false }
            position-=1;self.current=history[position];return true
        }
        if let before=list.last(where:{ $0<current }) { self.current=before;return true }
        guard repeats,let last=list.last,last != current else { return false }
        self.current=last;return true
    }
    public mutating func setShuffle(_ on:Bool) { shuffle=on;restartHistory() }
    public mutating func setFilter(_ next:PlayFilter) {
        guard next != filter,items.contains(where:{ next.allows($0.kind) }) else { return }
        filter=next
        if let current,next.allows(items[current].kind) { restartHistory();return }
        let list=visible
        current=shuffle ? list[random(list.count)]:(list.first { $0>(current ?? -1) } ?? list.first)
        restartHistory()
    }
    /// Adds items at the end. Files already in the list are not added again. Returns how many were added.
    @discardableResult public mutating func append(_ new:[PlayItem])->Int {
        var known=Set(items.map(\.url.standardizedFileURL))
        let fresh=new.filter { known.insert($0.url.standardizedFileURL).inserted }
        items+=fresh
        if current == nil { current=visible.first;restartHistory() }
        return fresh.count
    }
    /// Takes items out of the list (the files stay). When the current item goes, the next one in the list
    /// becomes current (or the one before, at the end). Returns true when the current item changed.
    @discardableResult public mutating func remove(_ indices:Set<Int>)->Bool {
        let gone=indices.filter { items.indices.contains($0) }
        guard !gone.isEmpty else { return false }
        let old=current
        let lostCurrent=old.map { gone.contains($0) } ?? false
        // The item to land on, in old numbers: the next kept visible one, else the last kept visible one before.
        var landing=old
        if lostCurrent,let old {
            let kept=visible.filter { !gone.contains($0) }
            landing=kept.first { $0>old } ?? kept.last { $0<old }
        }
        func shifted(_ index:Int)->Int { index-gone.filter { $0<index }.count }
        items=items.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        if !items.contains(where:{ filter.allows($0.kind) }) { filter = .all }
        current=landing.map(shifted) ?? visible.first
        history=history.filter { !gone.contains($0) }.map(shifted)
        seen=Set(seen.filter { !gone.contains($0) }.map(shifted))
        if let current,let at=history.firstIndex(of:current) { position=at } else { restartHistory() }
        return lostCurrent
    }
    public mutating func jump(to index:Int) { guard items.indices.contains(index) else { return };current=index;restartHistory() }

    private mutating func restartHistory() { history=current.map { [$0] } ?? [];position=0;seen=Set(history) }
    private func pickUnseen()->Int? {
        let pool=visible.filter { !seen.contains($0) && $0 != current }
        guard !pool.isEmpty else { return visible.first }
        return pool[random(pool.count)]
    }
}
