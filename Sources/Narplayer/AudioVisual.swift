import SwiftUI
import NarplayerCore

enum SongScene: Int, CaseIterable {
    // Raw values are saved in preferences. Dark keeps its old value and stays last in the picker.
    case cover = 0, ocean = 1, silk = 2, breath = 3, aurora = 4, horizon = 5
    case clouds = 6, pond = 7, lights = 8, prism = 10, flux = 11
    case spectrum = 12, oscilloscope = 13, tunnel = 14, songMap = 15, dark = 9

    var name: String { self == .songMap ? "Song Map" : String(describing: self).capitalized }
    static let defaultScene: Self = .prism
    static var animated: [Self] { allCases.filter { $0 != .cover && $0 != .dark } }

    func advanced(by offset: Int) -> Self {
        let scenes = Self.allCases
        let index = scenes.firstIndex(of: self) ?? 0
        return scenes[(index + offset % scenes.count + scenes.count) % scenes.count]
    }
}

/// The cover, the music-reactive scenes, or a dark screen.
struct AudioVisual: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var clock: PlaybackClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scene = model.visual
        switch scene {
        case .cover:
            picture
        case .dark:
            Color.black
        default:
            // Playback already supplies a 30 Hz clock. A paused or stalled song holds its frame.
            let seconds = reduceMotion ? 0 : clock.time
            let motion = reduceMotion ? Rhythm.Motion(level: 0.22) : model.rhythm.motion(at: seconds)
            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let ink = Ink(palette: model.palette, mood: model.colours)
                switch scene {
                case .ocean: ocean(context, size, ink, motion)
                case .silk: silk(context, size, ink, motion)
                case .breath: breath(context, size, ink, motion)
                case .aurora: aurora(context, size, ink, motion)
                case .horizon: horizon(context, size, ink, motion, seconds: seconds)
                case .clouds: clouds(context, size, ink, motion)
                case .pond: pond(context, size, ink, motion, seconds: seconds)
                case .lights: lights(context, size, ink, motion)
                case .prism: prism(context, size, ink, motion)
                case .flux: flux(context, size, ink, motion)
                case .spectrum:
                    spectrum(context, size, ink, model.classicAudio.spectrum(at: seconds), motion)
                case .oscilloscope:
                    oscilloscope(context, size, ink, model.classicAudio.waveform(at: seconds), motion)
                case .tunnel: tunnel(context, size, ink, motion, seconds: seconds)
                case .songMap: songMap(context, size, ink, motion, seconds: seconds)
                case .cover, .dark: return
                }
                vignette(context, size, ink)
            }
        }
    }

    private var picture: some View {
        VStack(spacing:18) {
            ZStack {
                RoundedRectangle(cornerRadius:20,style:.continuous).fill(Color.white.opacity(0.08))
                if let artwork=model.artwork { Image(nsImage:artwork).resizable().scaledToFill() }
                else { Image(systemName:"music.note").font(.system(size:80,weight:.light)).foregroundStyle(.white.opacity(0.5)) }
            }.frame(width:260,height:260).clipShape(RoundedRectangle(cornerRadius:20,style:.continuous)).shadow(radius:20)
            VStack(spacing:6) {
                Text(verbatim:model.title).font(.system(size:20,weight:.semibold,design:.rounded)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.center)
                if !model.artist.isEmpty { Text(verbatim:model.artist).font(.system(size:14)).foregroundStyle(.white.opacity(0.65)) }
            }.padding(.horizontal,40)
        }.padding(.bottom,80)
    }

    struct Ink {
        let palette: SongPalette
        let mood: SongColours

        var tide: Color { color(0.53, 0.57, 0.71) }
        var aqua: Color { color(0.46, 0.48, 0.91) }
        var blue: Color { color(0.58, 0.52, 0.82) }
        var lilac: Color { color(0.73, 0.39, 0.89) }
        var rose: Color { color(0.99, 0.43, 0.95) }
        var gold: Color { color(0.095, 0.47, 0.99) }
        var mist: Color { color(0.105, 0.075, 1) }

        /// Broad fields of light stay less saturated than the moving shapes.
        func atmosphere(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
            let family = palette.map(hue: hue, saturation: saturation)
            switch mood {
            case .soft:
                return Color(hue: family.hue, saturation: family.saturation * 0.87, brightness: brightness)
            case .night:
                return Color(hue: family.hue, saturation: min(0.66, family.saturation * 2.2),
                             brightness: 0.13 + (brightness - 0.54) * 0.45)
            case .bright:
                return Color(hue: family.hue, saturation: min(0.51, family.saturation * 1.28),
                             brightness: min(0.98, brightness + 0.017))
            }
        }

        func color(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
            let family = palette.map(hue: hue, saturation: saturation)
            let tone = mood.tone
            return Color(
                hue: family.hue,
                saturation: min(1, family.saturation * tone.saturation),
                brightness: min(1, tone.floor + brightness * tone.scale)
            )
        }

        func shade(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
            let family = palette.map(hue: hue, saturation: saturation)
            let gain: Double
            switch mood {
            case .soft: gain = 1
            case .night: gain = 0.54
            case .bright: gain = 1.10
            }
            return Color(hue: family.hue, saturation: family.saturation * 0.88, brightness: brightness * gain)
        }
    }

    func point(_ size: CGSize, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: size.width * x, y: size.height * y)
    }

    func background(_ context: GraphicsContext, _ size: CGSize, _ top: Color, _ bottom: Color) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: point(size, 0.42, 1)
        ))
    }

    private func vignette(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink) {
        let radius = hypot(size.width, size.height) / 2
        let edge = ink.mood == .night ? Color.black : ink.shade(0.64, 0.28, 0.38)
        let strength = ink.mood == .night ? 0.43 : 0.17
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.44),
                .init(color: edge.opacity(strength * 0.30), location: 0.78),
                .init(color: edge.opacity(strength), location: 1)
            ]),
            center: point(size, 0.5, 0.47), startRadius: 0, endRadius: radius
        ))
    }

    private func ellipse(_ center: CGPoint, _ radius: CGFloat, flatten: CGFloat = 1) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius * flatten,
                               width: radius * 2, height: radius * flatten * 2))
    }

    func glow(_ context: GraphicsContext, _ center: CGPoint, _ radius: CGFloat, _ color: Color, _ strength: Double) {
        context.fill(ellipse(center, radius), with: .radialGradient(
            Gradient(stops: [
                .init(color: color.opacity(strength), location: 0),
                .init(color: color.opacity(strength * 0.28), location: 0.48),
                .init(color: color.opacity(0), location: 1)
            ]),
            center: center, startRadius: 0, endRadius: radius
        ))
    }

    private func wave(_ x: Double, _ phase: Double, _ seed: Double) -> Double {
        0.72 * sin(x * 6.1 + phase + seed) + 0.28 * sin(x * 12.8 - phase * 0.62 + seed * 1.7)
    }

    private func trace(_ size: CGSize, samples: Int = 100, height: (Double) -> CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: height(0)))
        for i in 1...samples {
            let x = Double(i) / Double(samples)
            path.addLine(to: CGPoint(x: x * size.width, y: height(x)))
        }
        return path
    }

    private func below(_ path: Path, _ size: CGSize, to bottom: CGFloat) -> Path {
        var fill = path
        fill.addLine(to: CGPoint(x: size.width, y: bottom))
        fill.addLine(to: CGPoint(x: 0, y: bottom))
        fill.closeSubpath()
        return fill
    }

    private func ocean(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.55, 0.19, 0.91), ink.atmosphere(0.090, 0.19, 0.97))
        let side = min(size.width, size.height)
        let sun = point(size, 0.68, 0.34)
        glow(context, sun, side * 0.66, ink.mist, 0.45 + 0.14 * motion.level)
        glow(context, sun, side * 0.135, ink.gold, 0.34 + 0.18 * motion.pulse)
        let rim = side * 0.045
        context.fill(ellipse(sun, rim), with: .linearGradient(
            Gradient(colors: [ink.mist, ink.mist.opacity(0.65), ink.gold.opacity(0.36)]),
            startPoint: CGPoint(x: sun.x, y: sun.y - rim), endPoint: CGPoint(x: sun.x, y: sun.y + rim)
        ))
        let waterColours = [ink.color(0.56, 0.34, 0.83), ink.blue, ink.aqua, ink.tide]
        for (index, color) in waterColours.enumerated() {
            let layer = Double(index)
            let base = size.height * (0.50 + layer * 0.092)
            let lift = size.height * (0.024 + 0.067 * motion.level + 0.038 * motion.pulse) * (0.6 + layer * 0.16)
            func surface(_ x: Double) -> CGFloat {
                base + lift * wave(x, motion.drift * (0.22 + 0.06 * layer), 2.4 + layer * 1.62)
            }
            let ridge = trace(size, height: surface)
            let water = below(ridge, size, to: size.height)
            context.fill(water, with: .linearGradient(
                Gradient(colors: [color.opacity(0.94), ink.shade(0.54, 0.61, 0.48)]),
                startPoint: CGPoint(x: 0, y: base - lift), endPoint: CGPoint(x: 0, y: base + size.height * 0.31)
            ))
            var shimmer = context
            shimmer.clip(to: water)
            let reflectedSun = CGPoint(x: sun.x, y: surface(0.68))
            glow(shimmer, reflectedSun, side * (0.18 + 0.045 * layer), ink.mist, 0.30 + 0.19 * motion.pulse)
            for glint in 0..<4 {
                let center = 0.68 + 0.16 * (seeded(glint, index + 16) - 0.5)
                let extent = 0.018 + 0.019 * seeded(glint, index + 22)
                let depth = side * (0.012 + 0.015 * Double(glint))
                let left = CGPoint(x: size.width * (center - extent), y: surface(center - extent) + depth)
                let right = CGPoint(x: size.width * (center + extent), y: surface(center + extent) + depth)
                var glimmer = Path()
                glimmer.move(to: left)
                glimmer.addQuadCurve(to: right, control: CGPoint(x: size.width * center, y: surface(center) + depth))
                shimmer.stroke(glimmer, with: .linearGradient(
                    Gradient(colors: [.clear, ink.mist.opacity(0.33 + 0.19 * motion.pulse), .clear]),
                    startPoint: left, endPoint: right
                ), lineWidth: 0.9)
            }
            context.stroke(ridge, with: .linearGradient(
                Gradient(colors: [.clear, ink.mist.opacity(0.43 + 0.23 * motion.pulse), .clear]),
                startPoint: .zero, endPoint: point(size, 1, 0)
            ), lineWidth: 0.9)
        }
    }

    private func silk(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.095, 0.12, 0.95), ink.atmosphere(0.91, 0.19, 0.84))
        let side = min(size.width, size.height)
        glow(context, point(size, 0.31, 0.37), side * 0.60, ink.mist, 0.34 + 0.11 * motion.level)
        glow(context, point(size, 0.68, 0.60), side * 0.62, ink.lilac, 0.22)
        let spread = size.height * (0.10 + 0.12 * motion.level + 0.055 * motion.pulse)
        let phase = motion.drift * 0.34
        func fold(_ x: Double, _ lane: Double) -> CGFloat {
            let envelope = pow(max(0, sin(x * .pi)), 0.83)
            let curve = wave(x, phase, 1.42 + lane * 2.1)
            let drape = sin(x * 5.2 - phase * 0.62) * lane * 0.19
            return size.height * (0.53 - (x - 0.5) * 0.25 + 0.11 * lane + drape) + spread * envelope * curve
        }
        let shine = 0.58 + 0.12 * sin(phase * 0.68)
        for (index, color) in [ink.color(0.59, 0.48, 0.72), ink.lilac, ink.rose].enumerated() {
            let lane = Double(index) * 0.34 - 0.54
            var sheet = trace(size) { x in fold(x, lane) }
            for sample in (0...100).reversed() {
                let x = Double(sample) / 100
                sheet.addLine(to: CGPoint(x: x * size.width, y: fold(x, lane + 0.40)))
            }
            sheet.closeSubpath()
            context.fill(sheet, with: .linearGradient(
                Gradient(colors: [.clear, color.opacity(0.45), ink.rose.opacity(0.38 + 0.15 * motion.pulse), .clear]),
                startPoint: .zero, endPoint: point(size, 1, 0)
            ))
        }
        for line in 0..<15 {
            let lane = Double(line) / 14 - 0.54
            let ribbon = trace(size) { x in fold(x, lane) }
            let sheen = 0.39 + 0.20 * motion.pulse + 0.26 * (1 - abs(lane))
            let gradient = Gradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: ink.color(0.64, 0.51, 0.68).opacity(sheen * 0.72), location: 0.24),
                .init(color: ink.color(0.86, 0.47, 0.74).opacity(sheen), location: shine - 0.16),
                .init(color: ink.mist.opacity(sheen), location: shine),
                .init(color: .clear, location: 1)
            ])
            context.stroke(ribbon, with: .color(ink.lilac.opacity(0.025)), lineWidth: 6)
            context.stroke(ribbon, with: .linearGradient(gradient, startPoint: .zero, endPoint: point(size, 1, 0)), lineWidth: 1)
        }
    }

    private func breath(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.094, 0.16, 0.96), ink.atmosphere(0.45, 0.18, 0.84))
        let center = point(size, 0.5, 0.48)
        let side = min(size.width, size.height)
        let inhale = 0.012 * sin(motion.drift * 0.9)
        let radius = side * (0.16 + inhale + 0.060 * motion.level + 0.039 * motion.pulse)
        glow(context, center, radius * 2.8, ink.mist, 0.48 + 0.15 * motion.level)
        for i in (0..<3).reversed() {
            let distance = Double(i + 1)
            let contour = ellipse(center, radius + side * distance * (0.027 + 0.016 * motion.pulse))
            context.stroke(contour, with: .linearGradient(
                Gradient(colors: [ink.mist.opacity(0.80 / distance), ink.tide.opacity((0.32 + 0.27 * motion.pulse) / distance)]),
                startPoint: point(size, 0.46, 0.27), endPoint: point(size, 0.56, 0.71)
            ), lineWidth: 0.85)
        }
        let edge = Gradient(colors: [ink.mist.opacity(0.75), ink.rose.opacity(0.24), ink.lilac.opacity(0.57)])
        let orb = ellipse(center, radius)
        let angle = -2.05 + 0.43 * sin(motion.drift * 0.23)
        let highlight = CGPoint(x: center.x + radius * 0.56 * cos(angle), y: center.y + radius * 0.56 * sin(angle))
        context.fill(orb, with: .radialGradient(
            Gradient(colors: [ink.mist, ink.color(0.52, 0.22, 0.83), ink.shade(0.55, 0.49, 0.51)]),
            center: highlight, startRadius: 0, endRadius: radius * 1.35
        ))
        var inside = context
        inside.clip(to: orb)
        glow(inside, highlight, radius * 0.95, ink.gold, 0.46 + 0.20 * motion.pulse)
        glow(inside, CGPoint(x: center.x + radius * 0.42, y: center.y + radius * 0.72), radius * 0.94, ink.rose, 0.55)
        var caustic = Path()
        caustic.addArc(center: center, radius: radius * 0.94, startAngle: .radians(angle - 0.43),
                       endAngle: .radians(angle + 0.58), clockwise: false)
        let light = ink.mist.opacity(0.65 + 0.23 * motion.pulse)
        inside.stroke(caustic, with: .linearGradient(
            Gradient(colors: [.clear, light, .clear]),
            startPoint: CGPoint(x: center.x - radius, y: center.y), endPoint: CGPoint(x: center.x + radius * 0.2, y: center.y - radius)
        ), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        context.stroke(orb, with: .linearGradient(edge, startPoint: point(size, 0.35, 0.3), endPoint: point(size, 0.66, 0.64)), lineWidth: 1)
    }

    private func aurora(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.65, 0.53, 0.60), ink.atmosphere(0.90, 0.21, 0.87))
        let side = min(size.width, size.height)
        let phase = motion.drift * 0.23
        glow(context, point(size, 0.22, 0.51), side * 0.76, ink.blue, 0.48)
        glow(context, point(size, 0.80, 0.71), side * 0.62, ink.rose, 0.32)
        var stars = Path()
        for star in 0..<90 {
            let position = point(size, seeded(star, 1), seeded(star, 2) * 0.75)
            stars.addPath(ellipse(position, 0.35 + pow(seeded(star, 4), 4) * 0.95))
        }
        context.fill(stars, with: .linearGradient(
            Gradient(colors: [ink.mist.opacity(0.76), .clear]), startPoint: .zero, endPoint: point(size, 0, 0.76)
        ))

        // A curtain is brightest along its folded lower edge. Its fibres dissolve into the sky above.
        for (index, colour) in [ink.lilac, ink.aqua, ink.color(0.47, 0.35, 1)].enumerated() {
            let layer = Double(index)
            let amplitude = 0.09 + 0.09 * motion.level + 0.022 * motion.pulse
            let length = size.height * (0.25 + 0.15 * motion.level + 0.06 * motion.pulse)
            func ridge(_ x: Double) -> CGFloat {
                let fold = x + 0.045 * sin(x * 11 + phase + layer)
                let swell = wave(fold, phase * (1 + layer * 0.18), 1.65 * layer)
                return size.height * (0.42 + 0.115 * layer + amplitude * swell)
            }
            let edge = trace(size, samples: 180, height: ridge)
            // Fade along the curve itself, including the steep parts of a fold.
            var veil = context
            veil.addFilter(.blur(radius: max(1, side * 0.008)))
            veil.drawLayer { layer in
                for pass in 1...8 {
                    let distance = Double(pass) / 8
                    let reach = length * distance * distance
                    var ribbon = edge
                    for i in (0...60).reversed() {
                        let x = Double(i) / 60
                        ribbon.addLine(to: CGPoint(x: size.width * x, y: ridge(x) - reach))
                    }
                    ribbon.closeSubpath()
                    layer.fill(ribbon, with: .color(colour.opacity(0.103 * (1.2 - distance))))
                }
            }
            var fibres = Path()
            for fibre in 0..<190 {
                let x = (Double(fibre) + seeded(fibre, index + 16)) / 190
                let y = ridge(x)
                let reach = length * (0.14 + 0.52 * seeded(fibre, index + 20))
                fibres.move(to: CGPoint(x: size.width * x, y: y))
                fibres.addLine(to: CGPoint(x: size.width * x + reach * 0.16, y: y - reach))
            }
            context.stroke(fibres, with: .color(ink.mist.opacity(0.055 + 0.035 * motion.pulse)), lineWidth: 0.85)
            var haze = context
            haze.addFilter(.blur(radius: side * 0.022))
            haze.stroke(edge, with: .color(colour.opacity(0.49)), lineWidth: side * 0.038)
            context.stroke(edge, with: .linearGradient(
                Gradient(colors: [.clear, ink.mist.opacity(0.58 + 0.22 * motion.pulse), .clear]),
                startPoint: .zero, endPoint: point(size, 1, 0)
            ), lineWidth: 1.1)
        }
    }

    private func horizon(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion, seconds: Double) {
        let waterline = size.height * 0.65
        let side = min(size.width, size.height)
        let sun = point(size, 0.58, 0.34)
        background(context, size, ink.atmosphere(0.57, 0.32, 0.85), ink.atmosphere(0.06, 0.28, 0.99))
        glow(context, sun, side * 0.56, ink.gold, 0.47 + 0.13 * motion.pulse)
        glow(context, sun, side * 0.19, ink.mist, 0.58)
        context.fill(ellipse(sun, side * 0.056), with: .color(ink.mist.opacity(0.93)))

        let lake = Path(CGRect(x: 0, y: waterline, width: size.width, height: size.height - waterline))
        context.fill(lake, with: .linearGradient(
            Gradient(colors: [ink.color(0.07, 0.22, 0.96), ink.color(0.56, 0.30, 0.76), ink.shade(0.59, 0.45, 0.52)]),
            startPoint: CGPoint(x: 0, y: waterline), endPoint: point(size, 0, 1)
        ))

        // The middle ridge follows 32 seconds of the song. A valley leaves space for the reflection.
        let colours = [ink.color(0.025, 0.26, 0.94), ink.color(0.79, 0.24, 0.78),
                       ink.color(0.62, 0.43, 0.61), ink.shade(0.57, 0.52, 0.43)]
        for (index, colour) in colours.enumerated() {
            let layer = Double(index)
            let phase = motion.drift * (0.016 + layer * 0.009)
            let ridge = trace(size, samples: 220) { x in
                let time = seconds + (x - 0.5) * 32
                var music = 0.0
                if index == 2 && !reduceMotion {
                    music = (model.rhythm.level(at: time - 0.6) + 2 * model.rhythm.level(at: time)
                               + model.rhythm.level(at: time + 0.6)) / 4
                }
                let angle = x * 10 + 3.8 * layer + phase
                let crags = sin(angle) + 0.39 * sin(2.6 * angle + 1) + 0.14 * sin(6.7 * angle) + 0.07 * sin(13 * angle)
                let valley = pow(abs(x - 0.58), 1.28)
                let altitude = 0.23 - 0.075 * layer + valley * (0.14 + 0.024 * layer)
                let height = max(0, altitude + 0.039 * crags + 0.086 * music)
                return waterline - size.height * height
            }
            let hills = below(ridge, size, to: waterline)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [colour, colour.opacity(0.87), colour.opacity(0.58)]),
                startPoint: point(size, 0, 0.30 + 0.068 * layer), endPoint: point(size, 0, 0.68)
            )
            context.fill(hills, with: shading)
            var reflection = context
            reflection.clip(to: lake)
            reflection.opacity = 0.26 + 0.08 * layer
            reflection.translateBy(x: 0, y: waterline * 1.65)
            reflection.scaleBy(x: 1, y: -0.65)
            reflection.fill(hills, with: shading)
        }
        var water = context
        water.clip(to: lake)
        glow(water, CGPoint(x: sun.x, y: waterline), side * 0.25, ink.gold, 0.50 + 0.21 * motion.pulse)
        for shimmer in 0..<42 {
            let depth = Double(shimmer + 1) / 43
            let reach = side * (0.008 + 0.055 * seeded(shimmer, 42)) * (0.5 + depth)
            let x = sun.x + side * (0.027 + depth * 0.10) * sin(Double(shimmer) * 2.3 + motion.drift * 0.35)
            let y = waterline + side * depth * depth * 0.31
            let left = CGPoint(x: x - reach, y: y), right = CGPoint(x: x + reach, y: y)
            var glimmer = Path()
            glimmer.move(to: left)
            glimmer.addLine(to: right)
            water.stroke(glimmer, with: .linearGradient(
                Gradient(colors: [.clear, ink.mist.opacity((1 - depth) * (0.80 + 0.18 * motion.pulse)), .clear]),
                startPoint: left, endPoint: right
            ), lineWidth: 0.7 + depth * 1.4)
        }
    }

    private func clouds(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.58, 0.38, 0.88), ink.atmosphere(0.075, 0.31, 0.98))
        let side = min(size.width, size.height)
        let sun = point(size, 0.63, 0.36)
        glow(context, sun, side * 0.66, ink.gold, 0.57)
        glow(context, sun, side * 0.23, ink.mist, 0.65 + 0.16 * motion.pulse)
        context.fill(ellipse(sun, side * 0.069), with: .color(ink.mist.opacity(0.95)))

        // Soft banks of overlapping domes. Smaller billows turn past the light as the air moves.
        let shadows = [ink.color(0.02, 0.21, 0.88), ink.color(0.73, 0.23, 0.80),
                       ink.color(0.60, 0.27, 0.76), ink.color(0.63, 0.33, 0.68)]
        var sky = context
        sky.addFilter(.blur(radius: side * 0.0048))
        sky.drawLayer { haze in
            for (index, shade) in shadows.enumerated() {
                let layer = Double(index)
                let phase = motion.drift * (0.047 + 0.023 * layer) + 3.7 * layer
                let base = size.height * (0.57 + 0.13 * layer)
                let drift = size.width * 0.10 * sin(phase)
                let span = side * (0.091 + 0.021 * layer)
                let count = Int(ceil((size.width * 0.63) / span)) + 2
                var bank = Path()
                for dome in -count...count {
                    let x = size.width / 2 + drift + Double(dome) * span
                    let u = (x - drift) / size.width
                    let radius = span * (0.78 + 0.56 * seeded(dome, index + 80) + 0.10 * motion.level)
                    let slope = sin(u * 6 + phase) * 0.69 + 0.34 * sin(u * 12 - phase)
                    let y = base - side * 0.081 * slope
                    bank.addEllipse(in: CGRect(x: x - radius, y: y - radius * 0.86,
                                               width: radius * 2, height: radius * 1.72))
                    bank.addRect(CGRect(x: x - span * 0.53, y: y, width: span * 1.06, height: size.height))
                    let tuft = radius * (0.40 + 0.20 * seeded(dome, index + 42))
                    let crest = CGPoint(x: x + radius * 0.49, y: y - radius * (0.42 + 0.10 * cos(phase + Double(dome))))
                    bank.addPath(ellipse(crest, tuft, flatten: 0.84))
                }
                let rim = index < 2 ? ink.mist : ink.color(0.078, 0.11, 0.96)
                haze.fill(bank, with: .linearGradient(
                    Gradient(colors: [rim, shade, ink.shade(0.62, 0.30, 0.60)]),
                    startPoint: CGPoint(x: sun.x, y: base - span * 1.63),
                    endPoint: CGPoint(x: sun.x - span * 0.42, y: base + span * 1.32)
                ))
                var light = haze
                light.clip(to: bank)
                glow(light, CGPoint(x: sun.x, y: base - span), side * 0.57, ink.mist, 0.56 + 0.18 * motion.pulse)
                for tuft in 0..<12 {
                    let x = (Double(tuft) + 0.5) / 12 * size.width + drift
                    let y = base - span * (0.32 + seeded(tuft, index + 54))
                    glow(light, CGPoint(x: x, y: y), span * 1.12, rim, 0.32)
                }
            }
        }
    }

    private func pond(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion, seconds: Double) {
        background(context, size, ink.atmosphere(0.47, 0.26, 0.91), ink.atmosphere(0.57, 0.58, 0.67))
        let side = min(size.width, size.height)
        let light = point(size, 0.36, 0.35)
        glow(context, light, side * 0.63, ink.mist, 0.63 + 0.12 * motion.level)
        glow(context, point(size, 0.77, 0.52), side * 0.56, ink.aqua, 0.38)
        let deep = ink.shade(0.58, 0.66, 0.39)
        let glint = ink.color(0.11, 0.23, 1)
        for reflection in 0..<38 {
            let depth = seeded(reflection, 10)
            let phase = motion.drift * 0.36 + Double(reflection) * 5.2
            let x = light.x + side * (0.13 + depth * 0.32) * sin(phase)
            let y = size.height * (0.12 + 0.45 * depth + 0.017 * cos(phase))
            let length = side * (0.012 + 0.060 * seeded(reflection, 11))
            let brightness = pow(0.5 + 0.5 * sin(phase * 2.4), 2)
            let left = CGPoint(x: x - length, y: y)
            let right = CGPoint(x: x + length, y: y)
            var glimmer = Path()
            glimmer.move(to: left)
            glimmer.addQuadCurve(to: right, control: CGPoint(x: x, y: y + length * 0.08))
            context.stroke(glimmer, with: .linearGradient(
                Gradient(colors: [.clear, glint.opacity(brightness * 0.78), .clear]), startPoint: left, endPoint: right
            ), lineWidth: 0.8 + 1.3 * brightness)
        }

        func ripple(_ center: CGPoint, radius: Double, strength: Double) {
            let ellipseHeight = 0.35 + 0.24 * center.y / size.height
            let crest = ellipse(center, radius, flatten: ellipseHeight)
            let trough = ellipse(CGPoint(x: center.x, y: center.y + side * 0.003), radius, flatten: ellipseHeight)
            let start = CGPoint(x: center.x - radius, y: center.y - radius * 0.25)
            let end = CGPoint(x: center.x + radius, y: center.y + radius * 0.25)
            context.stroke(trough, with: .linearGradient(
                Gradient(colors: [.clear, deep.opacity(strength * 0.68), ink.aqua.opacity(strength * 0.36), .clear]),
                startPoint: start, endPoint: end
            ), lineWidth: max(1.6, side * 0.004))
            context.stroke(crest, with: .linearGradient(
                Gradient(colors: [ink.aqua.opacity(strength * 0.48), glint.opacity(strength),
                                  ink.mist.opacity(strength * 0.22), ink.mist.opacity(strength)]),
                startPoint: start, endPoint: end
            ), lineWidth: max(1.05, side * 0.0022))
        }

        // A low swell persists between notes. Its phase advances with accumulated song energy.
        let pool = point(size, 0.45 + 0.04 * sin(motion.drift * 0.21), 0.51)
        for i in 0..<5 {
            let phase = (0.09 * motion.drift + Double(i) / 5).truncatingRemainder(dividingBy: 1)
            ripple(pool, radius: side * (0.035 + phase * 0.59),
                   strength: sin(phase * .pi) * (0.58 - 0.28 * motion.level))
        }
        guard !reduceMotion else { return }
        let lifetime = 2.5
        for accent in model.rhythm.accents(at: seconds, within: lifetime).prefix(12) {
            let center = point(size, 0.18 + 0.64 * seeded(accent.step, 1), 0.29 + 0.43 * seeded(accent.step, 2))
            let fade = min(1, accent.age / 0.10) * pow(1 - accent.age / lifetime, 1.5)
            let strength = accent.strength * fade
            glow(context, center, side * 0.115, glint, 0.63 * strength)
            for ring in 0..<3 {
                let age = accent.age - Double(ring) * 0.14
                guard age > 0 else { continue }
                let radius = side * (0.009 + 0.49 * age / lifetime) * (0.77 + 0.23 * accent.strength)
                ripple(center, radius: radius, strength: strength * min(1, age / 0.13) * (1 - 0.23 * Double(ring)))
            }
        }
    }

    private func lights(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.72, 0.40, 0.72), ink.atmosphere(0.04, 0.42, 0.94))
        let side = min(size.width, size.height)
        glow(context, point(size, 0.24, 0.64), side * 0.81, ink.rose, 0.52)
        glow(context, point(size, 0.66, 0.54), side * 0.68, ink.gold, 0.42 + 0.11 * motion.level)
        let colors = [ink.gold, ink.lilac, ink.mist, ink.rose]
        for lamp in 0..<52 {
            let depth = seeded(lamp, 4)
            let rise = (seeded(lamp, 1) + motion.drift / (37 - 16 * depth)).truncatingRemainder(dividingBy: 1)
            let x = seeded(lamp, 3) + sin(motion.drift * 0.18 + Double(lamp)) * 0.037
            let center = point(size, x, 1.19 - rise * 1.38)
            let radius = side * (0.006 + 0.115 * pow(depth, 3)) * (1 + 0.16 * motion.level + 0.12 * motion.pulse)
            let fade = pow(sin(rise * .pi), 1.4)
            let flicker = 0.8 + 0.2 * sin(motion.drift * 0.49 + Double(lamp))
            let shine = fade * flicker * (0.59 + 0.17 * motion.level + 0.22 * motion.pulse * (1 - depth))
            let color = colors[lamp % colors.count]
            glow(context, center, radius * 2.25, color, shine * 0.49)
            let focus = 1 - depth
            let stops = Gradient(stops: [
                .init(color: ink.mist.opacity(shine * (0.20 + 0.72 * focus)), location: 0),
                .init(color: color.opacity(shine * 0.40), location: 0.48),
                .init(color: ink.mist.opacity(shine * 0.32), location: 0.78),
                .init(color: color.opacity(shine * 0.20), location: 0.87),
                .init(color: .clear, location: 1)
            ])
            context.fill(ellipse(center, radius), with: .radialGradient(stops, center: center, startRadius: 0, endRadius: radius))
            if depth < 0.45 {
                context.fill(ellipse(center, side * 0.0024), with: .color(ink.mist.opacity(shine)))
            }
        }
    }

    /// Stable positions across redraws and seeks.
    func seeded(_ seed: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed &* 7919 &+ salt &* 104_729 &+ 1))
        x ^= x >> 33
        x &*= 0xff51afd7ed558ccd
        x ^= x >> 33
        x &*= 0xc4ceb9fe1a85ec53
        x ^= x >> 33
        return Double(x % 100_000) / 100_000
    }
}

/// Colour families retain the contrast between a scene's body and its warmer highlights.
enum SongPalette: String, CaseIterable {
    // Keep the original values for saved preferences.
    case dawn, sunset, forest, berry, mono
    static let key = "songPalette"

    var name: String {
        switch self {
        case .dawn: return "Original"
        case .sunset: return "Peach"
        case .forest: return "Sea Glass"
        case .berry: return "Lilac"
        case .mono: return "Silver"
        }
    }

    func map(hue: Double, saturation: Double) -> (hue: Double, saturation: Double) {
        let warmth = (1 + cos((hue - 0.075) * 2 * .pi)) / 2
        let variation = sin((hue - 0.58) * 2 * .pi)

        func grade(_ body: Double, _ highlight: Double, _ strength: Double) -> (hue: Double, saturation: Double) {
            let distance = highlight - body
            let mapped = body + (distance - distance.rounded()) * warmth + 0.025 * variation
            return ((mapped + 2).truncatingRemainder(dividingBy: 1), min(1, saturation * strength))
        }

        switch self {
        case .dawn: return (hue,saturation)
        case .sunset: return grade(0.98, 0.11, 0.88)
        case .forest: return grade(0.51, 0.14, 0.83)
        case .berry: return grade(0.68, 0.94, 0.82)
        case .mono: return grade(0.60, 0.11, 0.16)
        }
    }
}

/// How strong the colours of the song views are. C moves to the next mood; View › Song Colours picks one.
enum SongColours:Int,CaseIterable {
    case soft,night,bright
    var name:String { switch self { case .soft:return "Soft";case .night:return "Night";case .bright:return "Bright" } }
    /// How a colour changes: its saturation is multiplied, and its brightness becomes floor + brightness × scale.
    var tone:(saturation:Double,floor:Double,scale:Double) {
        switch self {
        case .soft: return (0.83,0.15,0.84)
        case .night: return (0.90,0.15,0.61)
        case .bright: return (1,0.05,0.95)
        }
    }
}
