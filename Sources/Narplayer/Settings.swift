import SwiftUI
import AppKit
import NarplayerCore

/// What fills the screen around a photo or video in full screen.
enum StageBackground:String,CaseIterable {
    case ambient,white,black
    var name:String { switch self { case .ambient:return "Ambient";case .white:return "White";case .black:return "Black" } }
}

/// What happens when a video or song ends.
enum ItemEnd:String,CaseIterable {
    case next,again,stop
    var name:String { switch self { case .next:return "Play the next item";case .again:return "Play it again";case .stop:return "Stop" } }
}

/// Narplayer's settings, kept in the user's defaults. The Settings window changes them; the players read them.
enum PlayerSettings {
    static let photoBackgroundKey="photoBackground",photoGlassKey="photoGlass"
    static let videoBackgroundKey="videoBackground",videoEndKey="videoEnd",songEndKey="songEnd"
    /// The song view and colours are kept with the same keys as before (see PlayerModel).
    static let songViewKey="playerVisual",songColoursKey="playerColours"
    static func end(for kind:PlayItem.Kind)->ItemEnd {
        let key=kind == .audio ? songEndKey:videoEndKey
        return ItemEnd(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .next
    }
}

/// The Settings window: one page each for photos, videos and music.
@MainActor final class SettingsWindow:NSWindow {
    private static var shared:SettingsWindow?
    static func show() {
        let window=shared ?? SettingsWindow()
        shared=window
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    /// Self-test: draws each page to OUT-photo.png, OUT-audio.png and OUT-video.png, light or dark.
    static func drawPages(to output:URL,dark:Bool=false) {
        for page in SettingsView.Page.allCases {
            let view=NSHostingView(rootView:SettingsView(page:page).tint(Color.narplayer).background(Color(nsColor:.windowBackgroundColor)))
            view.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            view.frame=NSRect(x:0,y:0,width:520,height:440);view.layoutSubtreeIfNeeded()
            let window=NSWindow(contentRect:view.frame,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
            window.titlebarAppearsTransparent=true;window.contentView=view;window.layoutIfNeeded();view.display()
            if let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture)
                try? picture.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:output.path+"-"+page.rawValue.lowercased()+".png"))
            }
        }
    }
    private init() {
        super.init(contentRect:NSRect(x:0,y:0,width:520,height:440),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        title="Narplayer Settings";titleVisibility = .hidden;titlebarAppearsTransparent=true;isReleasedWhenClosed=false
        contentView=NSHostingView(rootView:SettingsView().tint(Color.narplayer))
        center()
    }
}

struct SettingsView:View {
    enum Page:String,CaseIterable,Identifiable {
        case photo="Photo",audio="Audio",video="Video"
        var id:String { rawValue }
        var symbol:String { switch self { case .photo:return "photo";case .audio:return "music.note";case .video:return "film" } }
    }
    @State private var page:Page
    init(page:Page = .photo) { _page=State(initialValue:page) }
    @AppStorage(PlayerSettings.photoBackgroundKey) private var photoBackground=StageBackground.ambient.rawValue
    @AppStorage(PlayerSettings.photoGlassKey) private var photoGlass=false
    @AppStorage(PlayerSettings.videoBackgroundKey) private var videoBackground=StageBackground.ambient.rawValue
    @AppStorage(PlayerSettings.videoEndKey) private var videoEnd=ItemEnd.next.rawValue
    @AppStorage(PlayerSettings.songEndKey) private var songEnd=ItemEnd.next.rawValue
    @AppStorage(PlayerSettings.songViewKey) private var songView=0
    @AppStorage(PlayerSettings.songColoursKey) private var songColours=SongColours.soft.rawValue

    var body:some View {
        VStack(spacing:0) {
            tabs
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    Text(page.rawValue).font(.system(size:24,weight:.bold))
                    switch page {
                    case .photo:photo
                    case .audio:audio
                    case .video:video
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,28).padding(.bottom,24)
            }
        }.frame(width:520,height:440)
    }
    /// The page buttons, centred at the top, as in Nar's Settings.
    private var tabs:some View {
        HStack(spacing:4) {
            ForEach(Page.allCases) { item in
                Button { page=item } label:{
                    Label(item.rawValue,systemImage:item.symbol).font(.system(size:12,weight:.semibold))
                        .padding(.horizontal,14).padding(.vertical,6)
                        .background(page == item ? Color.primary.opacity(0.1):Color.clear,in:Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).foregroundStyle(page == item ? Color.primary:Color.secondary)
                .accessibilityAddTraits(page == item ? .isSelected:[])
            }
        }.padding(.top,34).padding(.bottom,14).frame(maxWidth:.infinity)
    }

    private var photo:some View {
        GroupBox("Full screen") {
            VStack(alignment:.leading,spacing:14) {
                row("Background") { backgroundPicker($photoBackground) }
                note(photoNote)
                Divider()
                row("Glass") { Toggle("Glass",isOn:$photoGlass).labelsHidden().toggleStyle(.switch) }
                note("The background becomes frosted glass: what is behind the window shows softly through it.")
            }.padding(10)
        }
    }
    private var photoNote:String {
        switch StageBackground(rawValue:photoBackground) ?? .ambient {
        case .ambient: return "The colours at the photo's edges go on around it and fade into a light tint."
        case .white: return "A clean white around the photo."
        case .black: return "Black around the photo, as in a dark room."
        }
    }
    private var video:some View {
        VStack(alignment:.leading,spacing:18) {
            GroupBox("Full screen") {
                VStack(alignment:.leading,spacing:14) {
                    row("Background") { backgroundPicker($videoBackground) }
                    note("Ambient follows the video's colours as it plays.")
                }.padding(10)
            }
            GroupBox("Playing") {
                row("When a video ends") { endPicker($videoEnd) }.padding(10)
            }
        }
    }
    private var audio:some View {
        VStack(alignment:.leading,spacing:18) {
            GroupBox("Song view") {
                VStack(alignment:.leading,spacing:14) {
                    row("View") {
                        Picker("View",selection:$songView) {
                            ForEach(AudioVisual.names.indices,id:\.self) { Text(AudioVisual.names[$0]).tag($0) }
                        }.labelsHidden().frame(width:200)
                    }
                    row("Colours") {
                        Picker("Colours",selection:$songColours) {
                            ForEach(SongColours.allCases,id:\.rawValue) { Text($0.name).tag($0.rawValue) }
                        }.labelsHidden().pickerStyle(.segmented).frame(width:220)
                    }
                    note("A click on a song, or C, also changes these while it plays.")
                }.padding(10)
            }
            GroupBox("Playing") {
                row("When a song ends") { endPicker($songEnd) }.padding(10)
            }
        }
    }

    private func row<Content:View>(_ title:String,@ViewBuilder content:()->Content)->some View {
        HStack(alignment:.center,spacing:12) { Text(title);Spacer(minLength:8);content() }
    }
    private func note(_ text:String)->some View {
        Text(text).font(.system(size:11)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }
    private func backgroundPicker(_ value:Binding<String>)->some View {
        Picker("Background",selection:value) {
            ForEach(StageBackground.allCases,id:\.rawValue) { Text($0.name).tag($0.rawValue) }
        }.labelsHidden().pickerStyle(.segmented).frame(width:240)
    }
    private func endPicker(_ value:Binding<String>)->some View {
        Picker("End",selection:value) {
            ForEach(ItemEnd.allCases,id:\.rawValue) { Text($0.name).tag($0.rawValue) }
        }.labelsHidden().frame(width:200)
    }
}

/// Full screen: what fills the screen around a photo or video, as chosen in Settings.
struct FullScreenBackground:View {
    @ObservedObject var model:PlayerModel
    @AppStorage(PlayerSettings.photoBackgroundKey) private var photoBackground=StageBackground.ambient.rawValue
    @AppStorage(PlayerSettings.photoGlassKey) private var photoGlass=false
    @AppStorage(PlayerSettings.videoBackgroundKey) private var videoBackground=StageBackground.ambient.rawValue
    var body:some View {
        let photo=model.item?.kind == .photo
        let plain=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let choice=StageBackground(rawValue:photo ? photoBackground:videoBackground) ?? .ambient
        let glass=photo && photoGlass && !plain
        ZStack {
            if glass { GlassBackdrop() }
            Group {
                switch choice {
                // With Reduce Transparency on, the room keeps the plain system colour.
                case .ambient: if !plain { AmbientBackground(model:model) }
                case .white: Color.white
                case .black: Color.black
                }
            }.opacity(glass ? 0.45:1)
        }
        .background(WindowSeeThrough(on:glass))
        .allowsHitTesting(false)
    }
}

/// Frosted glass: what is behind the window, softly blurred.
struct GlassBackdrop:NSViewRepresentable {
    func makeNSView(context:Context)->NSVisualEffectView {
        let view=NSVisualEffectView();view.material = .fullScreenUI;view.blendingMode = .behindWindow;view.state = .active;return view
    }
    func updateNSView(_ view:NSVisualEffectView,context:Context) {}
}

/// Makes the window see-through while glass is on, so the glass can show what is behind it.
struct WindowSeeThrough:NSViewRepresentable {
    let on:Bool
    func makeNSView(context:Context)->NSView { NSView() }
    func updateNSView(_ view:NSView,context:Context) {
        let on=on
        DispatchQueue.main.async { Self.apply(on,to:view.window) }
    }
    static func dismantleNSView(_ view:NSView,coordinator:()) { apply(false,to:view.window) }
    static func apply(_ on:Bool,to window:NSWindow?) {
        guard let window,window.isOpaque == on else { return }
        window.isOpaque = !on
        window.backgroundColor=on ? .clear:.windowBackgroundColor
    }
}
