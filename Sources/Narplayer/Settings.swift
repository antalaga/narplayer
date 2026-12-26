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

/// Narplayer's settings, kept in the user's defaults. The Settings window changes them; the players read them.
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
    static let allKeys=[shuffleKey,repeatKey,ThemeColour.key,PanelAppearance.key,SongPalette.key,photoBackgroundKey,photoGlassKey,
                        videoBackgroundKey,videoEndKey,songEndKey,songViewKey,songColoursKey]
    static func reset() { allKeys.forEach(UserDefaults.standard.removeObject(forKey:)) }
    static func end(for kind:PlayItem.Kind)->ItemEnd {
        let key=kind == .audio ? songEndKey:videoEndKey
        return ItemEnd(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .next
    }
}

/// Settings open in a panel on the right side of the player window (see MediaPlayerView.settingsPanel).
@MainActor enum SettingsPages {
    /// Self-test: draws each page, as wide as the panel, to OUT-general.png, OUT-photo.png, OUT-audio.png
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
    enum Page:String,CaseIterable,Identifiable {
        case general="General",photo="Photo",audio="Audio",video="Video"
        var id:String { rawValue }
        var symbol:String { switch self { case .general:return "gearshape";case .photo:return "photo";case .audio:return "music.note";case .video:return "film" } }
    }
    /// The page shown last opens again.
    static let pageKey="settingsPage"
    @State private var page:Page
    init(page:Page?=nil) { _page=State(initialValue:page ?? Page(rawValue:UserDefaults.standard.string(forKey:Self.pageKey) ?? "") ?? .general) }
    @AppStorage(PlayerSettings.shuffleKey) private var shuffle=false
    @AppStorage(PlayerSettings.repeatKey) private var repeats=false
    @AppStorage(ThemeColour.key) private var theme=ThemeColour.ocean.rawValue
    @AppStorage(PanelAppearance.key) private var panelAppearance=PanelAppearance.system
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

    var body:some View {
        VStack(spacing:0) {
            tabs
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    switch page {
                    case .general:general
                    case .photo:photo
                    case .audio:audio
                    case .video:video
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.top,6).padding(.bottom,20)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .onChange(of:page) { new in UserDefaults.standard.set(new.rawValue,forKey:Self.pageKey) }
    }
    /// The page buttons: a symbol over its name, side by side.
    private var tabs:some View {
        HStack(spacing:2) {
            ForEach(Page.allCases) { item in
                Button { page=item } label:{
                    VStack(spacing:4) {
                        Image(systemName:item.symbol).font(.system(size:15,weight:.light))
                        Text(item.rawValue).font(.system(size:11,weight:page == item ? .medium:.regular))
                    }
                    .frame(maxWidth:.infinity).padding(.vertical,7)
                    .background(page == item ? AnyShapeStyle(.tint.opacity(0.10)):AnyShapeStyle(Color.clear),in:RoundedRectangle(cornerRadius:10,style:.continuous))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(page == item ? AnyShapeStyle(.tint):AnyShapeStyle(Color.secondary))
                .accessibilityAddTraits(page == item ? .isSelected:[])
            }
        }.padding(.horizontal,14).padding(.top,12).padding(.bottom,10)
    }

    private var general:some View {
        VStack(alignment:.leading,spacing:16) {
            section("Playing") {
                setting("Shuffle") { Choices(options:[(false,"Off"),(true,"On")],selection:$shuffle) }
                setting("At the end of the list") { Choices(options:[(false,"Stop"),(true,"Start again")],selection:$repeats) }
            }
            section("Appearance") {
                setting("App colour") {
                    HStack(alignment:.top,spacing:0) {
                        ForEach(ThemeColour.allCases,id:\.rawValue) { choice in
                            DotChoice(name:choice.name,fill:AnyShapeStyle(Color(nsColor:choice.colour)),on:theme == choice.rawValue) { theme=choice.rawValue }
                        }
                    }
                }
                setting("Panels") {
                    Choices(options:PanelAppearance.allCases.map { ($0,$0.name) },selection:$panelAppearance,perRow:3)
                }
            }
            section("Default player") {
                setting(defaultStatus) {
                    Button(defaultFor.allSatisfy { $0 } ? "Change…":"Make Narplayer the Default…") {
                        DefaultPlayer.ask()
                        Task { try? await Task.sleep(nanoseconds:1_500_000_000);defaultFor=DefaultPlayer.status() }
                    }.buttonStyle(ActionButtonStyle())
                }
            }
            Button("Reset All Settings…") { askReset=true }
                .buttonStyle(ActionButtonStyle(quiet:true))
                .frame(maxWidth:.infinity,alignment:.center).padding(.top,4)
                .alert("Reset all settings?",isPresented:$askReset) {
                    Button("Reset",role:.destructive) { PlayerSettings.reset() }
                    Button("Cancel",role:.cancel) {}
                } message:{ Text("Every choice in Settings goes back to how it was when Narplayer was new.") }
        }.onAppear { defaultFor=DefaultPlayer.status() }
    }
    /// Which kinds of file Finder opens in Narplayer, in a few words.
    private var defaultStatus:String {
        let names=zip(["Videos","Music","Photos"],defaultFor).filter { $0.1 }.map { $0.0 }
        if names.isEmpty { return "Finder opens your files in other apps." }
        if names.count == 3 { return "Finder opens videos, music and photos in Narplayer." }
        return "Finder opens \(names.joined(separator:" and ").lowercased()) in Narplayer."
    }
    private var photo:some View {
        section("Full screen") {
            setting("Background") { Choices(options:StageBackground.allCases.map { ($0.rawValue,$0.name) },selection:$photoBackground) }
            setting("Glass") { Choices(options:[(false,"Off"),(true,"On")],selection:$photoGlass) }
        }
    }
    private var video:some View {
        VStack(alignment:.leading,spacing:16) {
            section("Full screen") {
                setting("Background") { Choices(options:StageBackground.allCases.map { ($0.rawValue,$0.name) },selection:$videoBackground) }
            }
            section("Playing") {
                setting("When a video ends") { Choices(options:ItemEnd.allCases.map { ($0.rawValue,$0.name) },selection:$videoEnd) }
            }
        }
    }
    private var audio:some View {
        VStack(alignment:.leading,spacing:16) {
            section("Song view") {
                Picker(selection: Binding(
                    get: { SongScene(rawValue: songView) ?? .defaultScene },
                    set: { songView = $0.rawValue }
                )) {
                    ForEach(SongScene.allCases, id: \.self) { scene in
                        Text(scene.name).tag(scene)
                    }
                } label: {
                    Text("Visualization").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.8))
                }
                .pickerStyle(.menu)
                setting("Mood") { Choices(options:SongColours.allCases.map { ($0.rawValue,$0.name) },selection:$songColours) }
                setting("Colour") {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(SongPalette.allCases, id: \.rawValue) { family in
                            DotChoice(name: family.name, fill: paletteFill(family), on: songPalette == family) {
                                songPalette = family
                            }
                        }
                    }
                }
            }
            section("Playing") {
                setting("When a song ends") { Choices(options:ItemEnd.allCases.map { ($0.rawValue,$0.name) },selection:$songEnd) }
            }
        }
    }

    /// A group of settings on a card, with a small title over it.
    private func section<Content:View>(_ title:String,@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title.uppercased()).font(.system(size:10,weight:.medium)).kerning(0.6).foregroundStyle(.tertiary).padding(.leading,4)
            VStack(alignment:.leading,spacing:16) { content() }
                .padding(14).frame(maxWidth:.infinity,alignment:.leading)
                .background(Color.primary.opacity(0.03),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(Color.primary.opacity(0.05),lineWidth:0.5))
        }
    }
    /// One setting: its name, and its choices under it.
    private func setting<Content:View>(_ title:String,@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.system(size:12)).foregroundStyle(.primary.opacity(0.8)).fixedSize(horizontal:false,vertical:true)
            content()
        }
    }
    private func paletteFill(_ family: SongPalette) -> AnyShapeStyle {
        let mood = SongColours(rawValue: songColours) ?? .soft
        let ink = AudioVisual.Ink(palette: family, mood: mood)
        let colors = [ink.atmosphere(0.09, 0.19, 0.97), ink.color(0.56, 0.56, 0.75), ink.rose]
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// The one choice control in Settings: every option in sight on a track, the chosen one filled with the app colour.
/// Many options wrap into rows of `perRow`.
struct Choices<Value:Hashable>:View {
    let options:[(Value,String)]
    @Binding var selection:Value
    var perRow=4
    var body:some View {
        let rows=stride(from:0,to:options.count,by:perRow).map { Array(options[$0..<min($0+perRow,options.count)]) }
        let columns=min(perRow,options.count)
        VStack(spacing:3) {
            ForEach(rows.indices,id:\.self) { r in
                HStack(spacing:3) {
                    ForEach(rows[r].indices,id:\.self) { i in pill(rows[r][i]) }
                    // A short last row keeps the same pill width as the rows above it.
                    ForEach(0..<(columns-rows[r].count),id:\.self) { _ in Color.clear.frame(maxWidth:.infinity,maxHeight:1) }
                }
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.04),in:RoundedRectangle(cornerRadius:9,style:.continuous))
    }
    private func pill(_ option:(Value,String))->some View {
        let on=option.0 == selection
        return Button { selection=option.0 } label:{
            Text(option.1).font(.system(size:12,weight:on ? .medium:.regular)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? AnyShapeStyle(.tint):AnyShapeStyle(Color.secondary))
                .frame(maxWidth:.infinity).padding(.vertical,6)
                .background(on ? AnyShapeStyle(.tint.opacity(0.14)):AnyShapeStyle(Color.clear),in:RoundedRectangle(cornerRadius:7,style:.continuous))
                .animation(.easeOut(duration:0.15),value:on)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(option.1).accessibilityAddTraits(on ? .isSelected:[])
    }
}

/// A colour to choose: a dot with its name under it, ringed with the app colour when it is the chosen one.
struct DotChoice:View {
    let name:String
    let fill:AnyShapeStyle
    let on:Bool
    let action:()->Void
    var body:some View {
        Button(action:action) {
            VStack(spacing:4) {
                Circle().fill(fill).frame(width:22,height:22)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12),lineWidth:0.5))
                    .padding(3)
                    .overlay(Circle().strokeBorder(on ? AnyShapeStyle(.tint):AnyShapeStyle(Color.clear),lineWidth:1.5))
                Text(name).font(.system(size:10,weight:on ? .medium:.regular)).foregroundStyle(on ? AnyShapeStyle(.tint):AnyShapeStyle(Color.secondary))
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected:[])
    }
}

/// A button that does something (not a choice): the app colour on a light wash of it. Quiet is grey.
struct ActionButtonStyle:ButtonStyle {
    var quiet=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:12,weight:.medium))
            .foregroundStyle(quiet ? AnyShapeStyle(Color.secondary):AnyShapeStyle(.tint))
            .padding(.horizontal,12).padding(.vertical,6)
            .background(quiet ? AnyShapeStyle(Color.primary.opacity(0.04)):AnyShapeStyle(.tint.opacity(0.10)),in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .opacity(configuration.isPressed ? 0.6:1)
            .contentShape(Rectangle())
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
