import AppKit
import UniformTypeIdentifiers

/// Makes Narplayer the app that Finder uses for videos, music and photos.
/// Narplayer is always in Finder's Open With menu. On first launch it offers this once;
/// later the person can use Narplayer > Make Narplayer the Default Player.
@MainActor enum DefaultPlayer {
    static let offeredKey="offeredDefaultPlayer"
    /// Only types macOS plays by itself. Files such as MKV stay with their own app.
    /// `apple` is the app that gets a group back when its box is unchecked.
    static let groups:[(title:String,extensions:[String],initially:Bool,apple:String)]=[
        ("Videos (MP4, MOV, M4V)",["mp4","mov","m4v"],true,"/System/Applications/QuickTime Player.app"),
        ("Music (MP3, M4A, WAV, AIFF, FLAC)",["mp3","m4a","aac","wav","aiff","aif","flac","caf"],true,"/System/Applications/Music.app"),
        ("Photos (JPEG, PNG, HEIC, GIF)",["jpg","jpeg","png","heic","heif","gif","tiff","tif","bmp","webp"],false,"/System/Applications/Preview.app")
    ]

    /// Once, on the first launch. Self-tests and a launch with --no-default-offer skip it.
    static func offerOnce() {
        let defaults=UserDefaults.standard
        guard !defaults.bool(forKey:offeredKey),!CommandLine.arguments.contains("--no-default-offer") else { return }
        defaults.set(true,forKey:offeredKey)
        ask()
    }

    static func ask() {
        let alert=NSAlert()
        alert.messageText="Make Narplayer your default player?"
        alert.informativeText="Finder opens the checked files in Narplayer when you double-click them. Unchecked files open in Apple's own app."
        // The boxes show what Finder uses now. Before Narplayer is the default for anything, the usual choice.
        let now=status()
        let fresh = !now.contains(true)
        let boxes=zip(groups,now).map { group,on -> NSButton in
            let box=NSButton(checkboxWithTitle:group.title,target:nil,action:nil);box.state=(fresh ? group.initially:on) ? .on:.off;return box
        }
        let stack=NSStackView(views:boxes);stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=6
        stack.frame=NSRect(x:0,y:0,width:320,height:CGFloat(boxes.count)*24);alert.accessoryView=stack
        alert.addButton(withTitle:fresh ? "Make Default":"Save");alert.addButton(withTitle:fresh ? "Not Now":"Cancel")
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let chosen=zip(groups,boxes).filter { $0.1.state == .on }.flatMap { $0.0.extensions }
        // A group that Narplayer opens now and that is unchecked goes back to Apple's app.
        let back=zip(groups,zip(boxes,now)).filter { $0.1.0.state == .off && $0.1.1 }.map { (URL(fileURLWithPath:$0.0.apple),$0.0.extensions) }
        Task {
            if !chosen.isEmpty { await apply(chosen) }
            for (app,extensions) in back { await apply(extensions,to:app) }
        }
    }

    /// For each group: whether Finder now opens its first type in Narplayer.
    static func status()->[Bool] {
        groups.map { group in
            guard let ext=group.extensions.first,let type=UTType(filenameExtension:ext),
                  let app=NSWorkspace.shared.urlForApplication(toOpen:type) else { return false }
            return Bundle(url:app)?.bundleIdentifier == Bundle.main.bundleIdentifier
        }
    }

    static func apply(_ extensions:[String],to app:URL=Bundle.main.bundleURL) async {
        var seen=Set<String>(),failed:[String]=[]
        for ext in extensions {
            guard let type=UTType(filenameExtension:ext),seen.insert(type.identifier).inserted else { continue }
            do { try await NSWorkspace.shared.setDefaultApplication(at:app,toOpen:type) } catch { failed.append(ext.uppercased()) }
        }
        guard !failed.isEmpty else { return }
        let alert=NSAlert();alert.messageText="Some file types could not be changed."
        alert.informativeText="Not changed: \(failed.joined(separator:", ")). You can choose the app in Finder: Get Info > Open with > Change All."
        alert.runModal()
    }
}
