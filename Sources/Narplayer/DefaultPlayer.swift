import AppKit
import UniformTypeIdentifiers

/// Makes Narplayer the app that Finder uses for videos, music and photos.
/// Narplayer is always in Finder's Open With menu. On first launch it offers this once;
/// later the person can use Narplayer > Make Narplayer the Default Player.
@MainActor enum DefaultPlayer {
    static let offeredKey="offeredDefaultPlayer"
    /// Only types macOS plays by itself. Files such as MKV stay with their own app.
    static let groups:[(title:String,extensions:[String],initially:Bool)]=[
        ("Videos (MP4, MOV, M4V)",["mp4","mov","m4v"],true),
        ("Music (MP3, M4A, WAV, AIFF, FLAC)",["mp3","m4a","aac","wav","aiff","aif","flac","caf"],true),
        ("Photos (JPEG, PNG, HEIC, GIF)",["jpg","jpeg","png","heic","heif","gif","tiff","tif","bmp","webp"],false)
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
        alert.informativeText="Finder then opens these files in Narplayer when you double-click them. You can change this later in Finder: Get Info > Open with."
        let boxes=groups.map { group -> NSButton in let box=NSButton(checkboxWithTitle:group.title,target:nil,action:nil);box.state=group.initially ? .on:.off;return box }
        let stack=NSStackView(views:boxes);stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=6
        stack.frame=NSRect(x:0,y:0,width:320,height:CGFloat(boxes.count)*24);alert.accessoryView=stack
        alert.addButton(withTitle:"Make Default");alert.addButton(withTitle:"Not Now")
        NSApp.activate(ignoringOtherApps:true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let chosen=zip(groups,boxes).filter { $0.1.state == .on }.flatMap { $0.0.extensions }
        guard !chosen.isEmpty else { return }
        Task { await apply(chosen) }
    }

    /// For each group: whether Finder now opens its first type in Narplayer.
    static func status()->[Bool] {
        groups.map { group in
            guard let ext=group.extensions.first,let type=UTType(filenameExtension:ext),
                  let app=NSWorkspace.shared.urlForApplication(toOpen:type) else { return false }
            return Bundle(url:app)?.bundleIdentifier == Bundle.main.bundleIdentifier
        }
    }

    static func apply(_ extensions:[String]) async {
        var seen=Set<String>(),failed:[String]=[]
        let app=Bundle.main.bundleURL
        for ext in extensions {
            guard let type=UTType(filenameExtension:ext),seen.insert(type.identifier).inserted else { continue }
            do { try await NSWorkspace.shared.setDefaultApplication(at:app,toOpen:type) } catch { failed.append(ext.uppercased()) }
        }
        guard !failed.isEmpty else { return }
        let alert=NSAlert();alert.messageText="Some file types could not be changed."
        alert.informativeText="Narplayer is not the default for: \(failed.joined(separator:", ")). You can choose it in Finder: Get Info > Open with > Change All."
        alert.runModal()
    }
}
