import SwiftUI
import NarplayerCore

extension AudioVisual {
    /// Time recedes into the portal. A distant accent reaches the foreground on the beat.
    func tunnel(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion, seconds: Double) {
        background(context, size, ink.atmosphere(0.61, 0.41, 0.78), ink.atmosphere(0.93, 0.29, 0.87))
        let side = min(size.width, size.height)
        let phase = motion.drift * 0.24
        let center = point(size, 0.50 + 0.07 * sin(phase), 0.46 + 0.05 * cos(phase * 0.83))
        let depth = 4.0
        glow(context, point(size, 0.28, 0.23), side * 0.81, ink.lilac, 0.30)
        glow(context, center, side * 0.56, ink.aqua, 0.56 + 0.11 * motion.pulse)
        glow(context, center, side * 0.26, ink.mist, 0.83)

        func ring(distance: Double, level: Double) -> Path {
            let radius = side * (0.023 + 1.06 * pow(1 - distance, 2.2))
            let lean = phase * 0.35 + distance * 1.1
            let bend = (1 - distance) * 0.12
            let origin = CGPoint(x: center.x + side * bend * cos(phase + distance * 4),
                                 y: center.y + side * bend * sin(phase + distance * 4))
            func vertex(_ i: Int) -> CGPoint {
                let angle = Double(i) * .pi / 4 + lean
                let spread = 1 + (0.067 + 0.11 * level) * sin(angle * 3 + phase + 4 * distance)
                return CGPoint(x: origin.x + cos(angle) * radius * 1.20 * spread,
                               y: origin.y + sin(angle) * radius * 0.89 * spread)
            }
            func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            }
            var path = Path()
            path.move(to: midpoint(vertex(7), vertex(0)))
            for corner in 0..<8 {
                path.addQuadCurve(to: midpoint(vertex(corner), vertex(corner + 1)), control: vertex(corner))
            }
            path.closeSubpath()
            return path
        }

        // A slow current carries the glass layers. The brighter rings follow the upcoming accents.
        let layers = 12
        let travel = (motion.drift * 1.05).truncatingRemainder(dividingBy: 1)
        let shade = ink.shade(0.63, 0.48, 0.44)
        let frame = Path(CGRect(origin: .zero, size: size))
        let top = point(size, 0.20, 0.05), bottom = point(size, 0.82, 0.96)
        for index in (0..<layers).reversed() {
            let distance = (Double(index + 1) - travel) / Double(layers)
            let fade = sin(distance * .pi)
            let contour = ring(distance: distance, level: motion.level)
            var wall = frame
            wall.addPath(contour)
            let reflection = 0.5 + 0.5 * sin(distance * 9 + phase)
            context.fill(wall, with: .linearGradient(
                Gradient(colors: [shade.opacity(fade * 0.13), ink.aqua.opacity(fade * 0.052),
                                  ink.mist.opacity(fade * 0.09), ink.rose.opacity(fade * 0.15)]),
                startPoint: top, endPoint: bottom
            ), style: FillStyle(eoFill: true))
            context.stroke(contour, with: .linearGradient(
                Gradient(colors: [ink.mist.opacity(fade), shade.opacity(fade * 0.51),
                                  ink.mist.opacity(fade * (0.49 + 0.47 * reflection)), ink.lilac.opacity(fade)]),
                startPoint: top, endPoint: bottom
            ), lineWidth: 0.9 + (1 - distance) * 2.1)
        }
        for accent in model.rhythm.accents(at: seconds + depth, within: depth) {
            let distance = 1 - accent.age / depth
            let opacity = sin(distance * .pi) * accent.strength
            let contour = ring(distance: distance, level: motion.level)
            context.stroke(contour, with: .linearGradient(
                Gradient(colors: [ink.aqua.opacity(opacity), ink.mist.opacity(opacity),
                                  ink.gold.opacity(opacity * 0.84), ink.rose.opacity(opacity * 0.39)]),
                startPoint: top, endPoint: bottom
            ), lineWidth: 1.6 + 4.3 * (1 - distance))
        }
    }

    /// A circular overview of the whole song. The playhead travels clockwise through its dynamics.
    func songMap(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion, seconds: Double) {
        background(context, size, ink.atmosphere(0.093, 0.13, 0.97), ink.atmosphere(0.70, 0.19, 0.87))
        let center = point(size, 0.50, 0.47)
        let side = min(size.width, size.height)
        let radius = side * 0.31
        let progress = model.duration > 0 ? min(1, max(0, seconds / model.duration)) : 0
        let shadow = ink.mood == .night ? ink.mist : ink.shade(0.65, 0.52, 0.40)
        let cool = ink.mood == .night ? ink.aqua : ink.color(0.58, 0.64, 0.54)
        let midtone = ink.mood == .night ? ink.mist : ink.color(0.72, 0.48, 0.64)
        let warm = ink.mood == .night ? ink.gold : ink.color(0.025, 0.69, 0.75)
        glow(context, point(size, 0.25, 0.25), side * 0.65, ink.mist, 0.55)
        glow(context, center, side * 0.58, ink.lilac, 0.19 + 0.10 * motion.level)
        glow(context, center, radius, ink.mist, 0.80)

        func polar(_ fraction: Double, _ distance: Double) -> CGPoint {
            let angle = CGFloat(fraction * 2 * Double.pi - Double.pi / 2), reach = CGFloat(radius) * CGFloat(distance)
            return CGPoint(x: center.x + reach * cos(angle), y: center.y + reach * sin(angle))
        }

        let discRadius = radius * 1.22
        let disc = Path(ellipseIn: CGRect(x: center.x - discRadius, y: center.y - discRadius,
                                          width: discRadius * 2, height: discRadius * 2))
        context.fill(disc, with: .radialGradient(
            Gradient(colors: [ink.mist.opacity(0.39), ink.lilac.opacity(0.06), ink.mist.opacity(0.23)]),
            center: center, startRadius: 0, endRadius: discRadius
        ))
        for scale in [0.20, 0.29, 0.67, 1.16, 1.22] {
            let span = radius * scale
            let rect = CGRect(x: center.x - span, y: center.y - span, width: 2 * span, height: 2 * span)
            context.stroke(Path(ellipseIn: rect), with: .color(shadow.opacity(0.19)), lineWidth: 0.7)
        }

        let marks = 240
        let peaks = model.peaks
        let energy = model.rhythm.energy
        var engraving = Path()
        var waveform = Path()
        var played = Path()
        // Each radial stroke covers a full interval so brief transients survive at any song length.
        func maximum(_ values: [Float], at index: Int) -> Double {
            guard !values.isEmpty else { return 0 }
            let start = index * values.count / marks
            let end = max(start + 1, (index + 1) * values.count / marks)
            return Double(values[start..<end].max() ?? 0)
        }
        for i in 0..<marks {
            let fraction = Double(i) / Double(marks)
            engraving.move(to: polar(fraction, 1.22))
            engraving.addLine(to: polar(fraction, i.isMultiple(of: 20) ? 1.29 : 1.25))
            let peak = maximum(peaks, at: i)
            let rms = maximum(energy, at: i)
            let inlet = polar(fraction, 0.62 - 0.30 * rms)
            let outlet = polar(fraction, 0.68 + 0.46 * peak)
            waveform.move(to: inlet)
            waveform.addLine(to: outlet)
            if fraction <= progress {
                played.move(to: inlet)
                played.addLine(to: outlet)
            }
        }
        context.stroke(engraving, with: .color(shadow.opacity(0.44)), lineWidth: 0.85)
        let width = max(1.0, side * 0.0027)
        let style = StrokeStyle(lineWidth: width, lineCap: .round)
        context.stroke(waveform, with: .linearGradient(
            Gradient(colors: [cool, midtone, cool.opacity(0.82)]),
            startPoint: polar(0.88, 1.2), endPoint: polar(0.41, 1.2)
        ), style: style)
        context.stroke(played, with: .linearGradient(
            Gradient(colors: [warm, ink.rose, warm]),
            startPoint: polar(0.88, 1.2), endPoint: polar(0.41, 1.2)
        ), style: style)
        var elapsed = Path()
        elapsed.addArc(center: center, radius: discRadius, startAngle: .degrees(-90),
                       endAngle: .degrees(progress * 360 - 90), clockwise: false)
        context.stroke(elapsed, with: .color(warm.opacity(0.85)), lineWidth: width)
        let hub = side * (0.034 + 0.016 * motion.level + 0.010 * motion.pulse)
        context.fill(Path(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: 2 * hub, height: 2 * hub)),
                     with: .linearGradient(Gradient(colors: [ink.mist, ink.gold, warm]),
                                           startPoint: polar(0.90, 0.18), endPoint: polar(0.38, 0.18)))

        let needle = polar(progress, 1.22)
        var ray = Path()
        ray.move(to: polar(progress, 0.26))
        ray.addLine(to: needle)
        context.stroke(ray, with: .color(shadow.opacity(0.82)), lineWidth: 1.5)
        glow(context, needle, side * 0.060, ink.gold, 0.50 + 0.26 * motion.pulse)
        let marker = max(3, side * 0.008)
        let dot = Path(ellipseIn: CGRect(x: needle.x - marker, y: needle.y - marker,
                                         width: 2 * marker, height: 2 * marker))
        context.fill(dot, with: .color(ink.mist))
        context.stroke(dot, with: .color(shadow.opacity(0.38)), lineWidth: 0.75)
    }
}
