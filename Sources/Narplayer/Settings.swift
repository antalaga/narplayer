import SwiftUI
import AppKit
import NarplayerCore

/// What fills the screen around a photo or video in full screen.
enum StageBackground:String,CaseIterable {
    case ambient,white,black
    var name:String { switch self { case .ambient:return "Ambient";case .white:return "White";case .black:return "Black" } }
}

enum PanelAppearance: String, CaseIterable {
    case system, white, black

    static let key = "sidePanelAppearance"
    var name: String { switch self { case .system: return "System"; case .white: return "Light"; case .black: return "Dark" } }
    /// Nil follows the Mac.
    var scheme: ColorScheme? { switch self { case .system: return nil; case .white: return .light; case .black: return .dark } }
}

/// How large the playlist, Settings and Adjust are. The control bar always keeps its size.
enum PanelSize:String,CaseIterable {
    case small,medium,large
    static let key="panelSize"
    static var current:PanelSize { PanelSize(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .medium }
    var name:String { switch self { case .small:return "Small";case .medium:return "Medium";case .large:return "Large" } }
    var scale:CGFloat { switch self { case .small:return 1;case .medium:return 1.15;case .large:return 1.3 } }
}

/// The app's colour: a few to choose from, kept simple. Blue is the default.
enum ThemeColour:String,CaseIterable {
    case ocean,violet,pomegranate,amber,forest,graphite
    static let key="themeColour"
    static var current:ThemeColour { ThemeColour(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .ocean }
    var name:String {
        switch self { case .pomegranate:return "Red";case .amber:return "Orange";case .forest:return "Green";case .ocean:return "Blue";case .violet:return "Purple";case .graphite:return "Grey" }
    }
    var colour:NSColor {
        switch self {
        case .pomegranate: return NSColor(srgbRed:0.89,green:0.16,blue:0.29,alpha:1)
        case .amber: return NSColor(srgbRed:0.93,green:0.56,blue:0.11,alpha:1)
        case .forest: return NSColor(srgbRed:0.20,green:0.62,blue:0.38,alpha:1)
        case .ocean: return NSColor(srgbRed:0.20,green:0.47,blue:0.90,alpha:1)
        case .violet: return NSColor(srgbRed:0.53,green:0.37,blue:0.87,alpha:1)
        case .graphite: return NSColor(srgbRed:0.45,green:0.47,blue:0.50,alpha:1)
        }
    }
}

extension ThemeColour {
    /// The window's colour around the picture: a faint tone of the chosen colour, light or dark with the system.
    /// It reads the choice each time it is drawn, so a new choice shows at the next redraw.
    static let surface=NSColor(name:nil) { appearance in current.tone(dark:appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua) }
    func tone(dark:Bool)->NSColor {
        var h:CGFloat=0,s:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        (colour.usingColorSpace(.sRGB) ?? colour).getHue(&h,saturation:&s,brightness:&b,alpha:&a)
        return dark ? NSColor(hue:h,saturation:s*0.30,brightness:0.16,alpha:1)
                    : NSColor(hue:h,saturation:s*0.09,brightness:0.935,alpha:1)
    }
}

/// Gives a view tree the chosen colour, and changes it at once when another is chosen.
struct Themed:ViewModifier {
    @AppStorage(ThemeColour.key) private var theme=ThemeColour.ocean.rawValue
    func body(content:Content)->some View { content.tint(Color(nsColor:(ThemeColour(rawValue:theme) ?? .ocean).colour)) }
}
extension View { func themed()->some View { modifier(Themed()) } }

/// What happens when a video or song ends.
enum ItemEnd:String,CaseIterable {
    case next,again,stop
    var name:String { switch self { case .next:return "Play next";case .again:return "Repeat";case .stop:return "Stop" } }
}

/// Narplayer's settings, kept in the user's defaults. The Settings panel changes them; the players read them.
enum PlayerSettings {
    static let photoBackgroundKey="photoBackground",photoGlassKey="photoGlass"
    static let videoBackgroundKey="videoBackground",videoEndKey="videoEnd",songEndKey="songEnd"
    /// The song view and colours are kept with the same keys as before (see PlayerModel).
    static let songViewKey="playerVisual",songColoursKey="playerColours"
    static var songView: SongScene {
        let value = UserDefaults.standard.object(forKey: songViewKey) as? Int
        return value.flatMap(SongScene.init(rawValue:)) ?? .defaultScene
    }
    static let shuffleKey="playerShuffle"
    /// After the last item: start again at the first, or stop there (the default).
    static let repeatKey="playerRepeat"
    static var repeats:Bool { UserDefaults.standard.bool(forKey:repeatKey) }
    /// Every choice on the Settings pages. Reset removes them, so each one goes back to its default.
    static let allKeys=[shuffleKey,repeatKey,ThemeColour.key,PanelAppearance.key,PanelSize.key,SongPalette.key,photoBackgroundKey,photoGlassKey,
                        videoBackgroundKey,videoEndKey,songEndKey,songViewKey,songColoursKey]
    static func reset() { allKeys.forEach(UserDefaults.standard.removeObject(forKey:)) }
    static func end(for kind:PlayItem.Kind)->ItemEnd {
        let key=kind == .audio ? songEndKey:videoEndKey
        return ItemEnd(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .next
    }
}

/// Settings open in a panel on the right side of the player window (see MediaPlayerView.settingsPanel).
@MainActor enum SettingsPages {
    /// Self-test: draws each page, as wide as the panel, to OUT-photo.png, OUT-audio.png
    /// and OUT-video.png, light or dark.
    static func draw(to output:URL,dark:Bool=false) {
        for page in SettingsView.Page.allCases {
            let view=NSHostingView(rootView:SettingsView(page:page).themed().modifier(PanelSurface()))
            view.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            view.frame=NSRect(x:0,y:0,width:MediaPlayerView.settingsWidth,height:620);view.layoutSubtreeIfNeeded()
            let window=NSWindow(contentRect:view.frame,styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
            window.titlebarAppearsTransparent=true;window.contentView=view;window.layoutIfNeeded();view.display()
            if let picture=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:picture)
                try? picture.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:output.path+"-"+page.rawValue.lowercased()+".png"))
            }
        }
    }
}

struct SettingsView:View {
    /// The settings for one kind of file, under the general ones.
    enum Page:String,CaseIterable,Identifiable {
        case photo="Photo",audio="Audio",video="Video"
        var id:String { rawValue }
        init(_ kind:PlayItem.Kind?) { switch kind { case .audio?:self = .audio;case .video?:self = .video;default:self = .photo } }
    }
    @State private var page:Page
    /// The kind of the file on screen: its page is the one chosen.
    private let kind:PlayItem.Kind?
    private let close:()->Void
    init(kind:PlayItem.Kind?=nil,page:Page?=nil,close:@escaping ()->Void={}) { self.kind=kind;self.close=close;_page=State(initialValue:page ?? Page(kind)) }
    @AppStorage(PlayerSettings.shuffleKey) private var shuffle=false
    @AppStorage(PlayerSettings.repeatKey) private var repeats=false
    @AppStorage(ThemeColour.key) private var theme=ThemeColour.ocean.rawValue
    @AppStorage(PanelAppearance.key) private var panelAppearance=PanelAppearance.system
    @AppStorage(PanelSize.key) private var size=PanelSize.medium
    @AppStorage(SongPalette.key) private var songPalette=SongPalette.dawn
    @AppStorage(PlayerSettings.photoBackgroundKey) private var photoBackground=StageBackground.ambient.rawValue
    @AppStorage(PlayerSettings.photoGlassKey) private var photoGlass=false
    @AppStorage(PlayerSettings.videoBackgroundKey) private var videoBackground=StageBackground.ambient.rawValue
    @AppStorage(PlayerSettings.videoEndKey) private var videoEnd=ItemEnd.next.rawValue
    @AppStorage(PlayerSettings.songEndKey) private var songEnd=ItemEnd.next.rawValue
    @AppStorage(PlayerSettings.songViewKey) private var songView=SongScene.defaultScene.rawValue
    @AppStorage(PlayerSettings.songColoursKey) private var songColours=SongColours.soft.rawValue
    @State private var askReset=false
    /// Whether Finder opens videos, music and photos in Narplayer.
    @State private var defaultFor=[false,false,false]

    private var u:CGFloat { size.scale }
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text("Settings").font(.system(size:13*u,weight:.semibold))
                Spacer()
                HeaderButton(symbol:"xmark",help:"Close Settings",action:close)
            }.padding(.leading,16*u).padding(.trailing,10*u).padding(.vertical,10*u)
            // It scrolls when the window is too low for the rows. The panel's height is MediaPlayerView.settingsHeight.
            ViewThatFits(in:.vertical) {
                rows
                ScrollView { rows }
            }
        }
        .onChange(of:kind) { new in if new != nil { page=Page(new) } }
    }
    /// The general settings are always there. Under them are those for photos, songs or videos.
    private var rows:some View {
        VStack(spacing:0) {
            general
            tabs.padding(.top,8*u).padding(.bottom,6*u)
            switch page {
            case .photo:photo
            case .audio:audio
            case .video:video
            }
        }.padding(.horizontal,16*u).padding(.bottom,10*u)
    }
    private var tabs:some View { PillTabs(options:Page.allCases.map { ($0,$0.rawValue) },selection:$page).padding(.horizontal,-6*u) }

    @ViewBuilder private var general:some View {
        toggle("Play in random order",$shuffle,"Shuffle: the next file is chosen at random.")
        toggle("Repeat the playlist",$repeats,"After the last file, start again with the first one.")
        setting("App colour","The colour of buttons and selections, and a light tone around the picture.") {
            ForEach(ThemeColour.allCases,id:\.rawValue) { choice in
                DotChoice(name:choice.name,fill:AnyShapeStyle(Color(nsColor:choice.colour)),on:theme == choice.rawValue) { theme=choice.rawValue }
            }
        }
        menu("Panel size","How large the playlist, Settings and Adjust are.",$size,PanelSize.allCases.map { ($0,$0.name) })
        menu("Light or dark panels","System follows your Mac. Light and Dark stay the same all day.",$panelAppearance,PanelAppearance.allCases.map { ($0,$0.name) })
        setting("Open files with Nar Player",defaultStatus) {
            Button(defaultFor.allSatisfy { $0 } ? "Change…":"Set…") {
                DefaultPlayer.ask()
                Task { try? await Task.sleep(nanoseconds:1_500_000_000);defaultFor=DefaultPlayer.status() }
            }.controlSize(size == .small ? .small:.regular)
        }.onAppear { defaultFor=DefaultPlayer.status() }
        setting("Reset all settings","Everything here goes back to how it was at the start.") {
            Button("Reset…") { askReset=true }.controlSize(size == .small ? .small:.regular)
                .alert("Reset all settings?",isPresented:$askReset) {
                    Button("Reset",role:.destructive) { PlayerSettings.reset() }
                    Button("Cancel",role:.cancel) {}
                } message:{ Text("Every choice in Settings goes back to how it was when Narplayer was new.") }
        }
    }
    /// Which kinds of file Finder opens in Narplayer, in a few words.
    private var defaultStatus:String {
        let names=zip(["Videos","Music","Photos"],defaultFor).filter { $0.1 }.map { $0.0 }
        if names.isEmpty { return "Finder opens your files in other apps." }
        if names.count == 3 { return "Finder opens videos, music and photos in Narplayer." }
        return "Finder opens \(names.joined(separator:" and ").lowercased()) in Narplayer."
    }
    @ViewBuilder private var photo:some View {
        menu("Background in full screen","What fills the space around the photo. Ambient is a soft glow in its own colours.",$photoBackground,StageBackground.allCases.map { ($0.rawValue,$0.name) })
        toggle("Frosted glass in full screen",$photoGlass,"Your desktop shines through softly around the photo.")
    }
    @ViewBuilder private var video:some View {
        menu("Background in full screen","What fills the space around the video. Ambient is a soft glow in its own colours.",$videoBackground,StageBackground.allCases.map { ($0.rawValue,$0.name) })
        menu("When a video ends","What happens after the last second of a video.",$videoEnd,ItemEnd.allCases.map { ($0.rawValue,$0.name) })
    }
    @ViewBuilder private var audio:some View {
        menu("Visualization","The moving picture while a song plays. A click on it shows the next one.",Binding(get:{ SongScene(rawValue:songView) ?? .defaultScene },set:{ songView=$0.rawValue }),SongScene.allCases.map { ($0,$0.name) })
        menu("Colour mood","How soft or strong the colours of the visualization are.",$songColours,SongColours.allCases.map { ($0.rawValue,$0.name) })
        setting("Visualization colour","The colours of the visualization.") {
            ForEach(SongPalette.allCases,id:\.rawValue) { family in
                DotChoice(name:family.name,fill:paletteFill(family),on:songPalette == family) { songPalette=family }
            }
        }
        menu("When a song ends","What happens after the last second of a song.",$songEnd,ItemEnd.allCases.map { ($0.rawValue,$0.name) })
    }

    /// One setting on one line: its name on the left, its control on the right. Resting the pointer on it explains it.
    private func setting<Content:View>(_ title:String,_ about:String,@ViewBuilder content:()->Content)->some View {
        HStack(spacing:4) {
            Text(title).font(.system(size:13*u)).lineLimit(1)
            Spacer(minLength:8)
            content()
        }.frame(height:34*u).contentShape(Rectangle()).help(about)
    }
    private func toggle(_ title:String,_ on:Binding<Bool>,_ about:String)->some View {
        setting(title,about) { Toggle(title,isOn:on).toggleStyle(.switch).controlSize(size == .small ? .mini:size == .medium ? .small:.regular).labelsHidden() }
    }
    private func menu<Value:Hashable>(_ title:String,_ about:String,_ selection:Binding<Value>,_ options:[(Value,String)])->some View {
        setting(title,about) {
            Menu {
                Picker(title,selection:selection) { ForEach(options.indices,id:\.self) { Text(options[$0].1).tag(options[$0].0) } }
                    .pickerStyle(.inline).labelsHidden()
            } label:{
                HStack(spacing:5) {
                    Text(options.first { $0.0 == selection.wrappedValue }?.1 ?? "").font(.system(size:13*u))
                    Image(systemName:"chevron.up.chevron.down").font(.system(size:9*u,weight:.semibold))
                }.foregroundStyle(.primary.opacity(0.65)).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(title)
        }
    }
    private func paletteFill(_ family: SongPalette) -> AnyShapeStyle {
        let mood = SongColours(rawValue: songColours) ?? .soft
        let ink = AudioVisual.Ink(palette: family, mood: mood)
        let colors = [ink.atmosphere(0.09, 0.19, 0.97), ink.color(0.56, 0.56, 0.75), ink.rose]
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// A colour to choose: a dot, ringed when it is the chosen one. Its name shows when the pointer rests on it.
struct DotChoice:View {
    let name:String
    let fill:AnyShapeStyle
    let on:Bool
    let action:()->Void
    @AppStorage(PanelSize.key) private var size=PanelSize.medium
    private var u:CGFloat { size.scale }
    var body:some View {
        Button(action:action) {
            Circle().fill(fill).frame(width:16*u,height:16*u)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12),lineWidth:0.5))
                .padding(3*u)
                .overlay(Circle().strokeBorder(on ? Color.primary.opacity(0.55):Color.clear,lineWidth:1.5))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected:[])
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
        window.backgroundColor=on ? .clear:ThemeColour.surface
    }
}
