import SwiftUI
import NarplayerCore

extension AudioVisual {
    /// Segmented level meters and falling peak markers, arranged from bass to treble.
    func spectrum(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ bands: [ClassicAudio.Band],
                  _ motion: Rhythm.Motion) {
        let side = min(size.width, size.height)
        background(context, size, ink.atmosphere(0.10, 0.13, 0.96), ink.atmosphere(0.48, 0.23, 0.87))
        glow(context, point(size, 0.27, 0.28), side * 0.72, ink.mist, 0.42)
        glow(context, point(size, 0.41, 0.74), side * 0.63, ink.aqua, 0.20 + 0.18 * motion.pulse)

        let graph = CGRect(x: size.width * 0.07, y: size.height * 0.13, width: size.width * 0.86, height: size.height * 0.64)
        let count = 20
        let height = graph.height / CGFloat(count)
        let pitch = graph.width / CGFloat(bands.count)
        let width = pitch * 0.72
        let gap = max(1, height * 0.27)

        for (index, band) in bands.enumerated() {
            let x = graph.minX + CGFloat(index) * pitch + (pitch - width) / 2
            let fraction = Double(index) / Double(bands.count - 1)
            let hue = 0.46 + fraction * 0.14
            let base = classicColour(ink, hue: hue, saturation: 0.51, daylight: 0.57)
            let sheen = classicColour(ink, hue: hue - 0.022, saturation: 0.32, daylight: 0.73)
            let tip = classicColour(ink, hue: 0.10 - fraction * 0.026, saturation: 0.53, daylight: 0.64)
            let warm = classicColour(ink, hue: 0.12, saturation: 0.38, daylight: 0.81)
            var empty = Path()
            for segment in 0..<count {
                let y = graph.maxY - CGFloat(segment + 1) * height
                let rect = CGRect(x: x, y: y, width: width, height: max(0, height - gap))
                let radius = min(3, rect.height / 4)
                let illumination = min(1, max(0, band.level * Double(count) - Double(segment)))
                let high = Double(segment) / Double(count - 1) > 0.72
                if illumination == 0 {
                    empty.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius))
                } else {
                    let top = high ? warm : sheen
                    let bottom = high ? tip : base
                    context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .linearGradient(
                        Gradient(colors: [top.opacity(illumination), bottom.opacity(illumination)]),
                        startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    ))
                }
            }
            context.fill(empty, with: .linearGradient(
                Gradient(colors: [base.opacity(0.025), base.opacity(0.13)]),
                startPoint: CGPoint(x: x, y: graph.minY), endPoint: CGPoint(x: x, y: graph.maxY)
            ))
            if band.peak > 0.02 {
                let y = graph.maxY - CGFloat(band.peak) * graph.height - height * 0.22
                let cap = CGRect(x: x, y: y, width: width, height: max(1, height * 0.16))
                context.fill(Path(roundedRect: cap, cornerRadius: 1), with: .color(tip.opacity(0.88)))
            }
        }

        // The labels line up with the centres of their logarithmic bands.
        if graph.width > 230 {
            for (index, label) in [(0, "63"), (3, "250"), (9, "1k"), (15, "4k")] {
                let legend = classicColour(ink, hue: 0.53, saturation: 0.20, daylight: 0.32)
                context.draw(Text(label).font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(legend.opacity(0.68)),
                    at: CGPoint(x: graph.minX + (CGFloat(index) + 0.5) * pitch,
                                y: graph.maxY + 15))
            }
        }
    }

    /// A luminous trace on a quiet graticule, drawn from the actual PCM samples.
    func oscilloscope(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ samples: ArraySlice<Int8>,
                      _ motion: Rhythm.Motion) {
        let side = min(size.width, size.height)
        background(context, size, ink.atmosphere(0.52, 0.15, 0.96), ink.atmosphere(0.68, 0.24, 0.88))
        glow(context, point(size, 0.33, 0.42), side * 0.60, ink.mist, 0.55)
        glow(context, point(size, 0.72, 0.60), side * 0.63, ink.lilac, 0.22 + 0.12 * motion.pulse)

        let graph = CGRect(x: 0, y: size.height * 0.11, width: size.width, height: size.height * 0.70)
        let cyan = classicColour(ink, hue: 0.49, saturation: 0.54, daylight: 0.50)
        let violet = classicColour(ink, hue: 0.68, saturation: 0.44, daylight: 0.58)
        let blue = classicColour(ink, hue: 0.58, saturation: 0.65, daylight: 0.45)
        let gridInk = classicColour(ink, hue: 0.59, saturation: 0.26, daylight: 0.49)

        var columns = Path()
        for column in 1..<12 {
            let x = graph.width * CGFloat(column) / 12
            columns.move(to: CGPoint(x: x, y: graph.minY))
            columns.addLine(to: CGPoint(x: x, y: graph.maxY))
        }
        context.stroke(columns, with: .linearGradient(
            Gradient(colors: [.clear, gridInk.opacity(0.19), .clear]),
            startPoint: CGPoint(x: 0, y: graph.minY), endPoint: CGPoint(x: 0, y: graph.maxY)
        ), lineWidth: 0.7)
        var rows = Path()
        for row in 1..<8 {
            let y = graph.minY + graph.height * CGFloat(row) / 8
            rows.move(to: CGPoint(x: graph.minX, y: y))
            rows.addLine(to: CGPoint(x: graph.maxX, y: y))
        }
        let left = CGPoint(x: graph.minX, y: graph.midY)
        let right = CGPoint(x: graph.maxX, y: graph.midY)
        context.stroke(rows, with: .linearGradient(
            Gradient(colors: [.clear, gridInk.opacity(0.18), .clear]), startPoint: left, endPoint: right
        ), lineWidth: 0.7)

        var axis = Path()
        for tick in 0...50 {
            let x = graph.minX + graph.width * CGFloat(tick) / 50
            let length = tick.isMultiple(of: 5) ? 3.0 : 1.5
            axis.move(to: CGPoint(x: x, y: graph.midY - length))
            axis.addLine(to: CGPoint(x: x, y: graph.midY + length))
        }
        context.stroke(axis, with: .linearGradient(
            Gradient(colors: [.clear, gridInk.opacity(0.52), .clear]), startPoint: left, endPoint: right
        ), lineWidth: 0.8)
        var trace = Path()
        if samples.isEmpty {
            trace.move(to: CGPoint(x: graph.minX, y: graph.midY))
            trace.addLine(to: CGPoint(x: graph.maxX, y: graph.midY))
        } else {
            for (index, sample) in samples.enumerated() {
                let x = Double(index) / Double(samples.count - 1)
                let edge = min(1, 9 * min(x, 1 - x))
                let taper = edge * edge * (3 - 2 * edge)
                let y = tanh(Double(sample) / 127 * 1.8) * taper
                let vertex = CGPoint(x: graph.minX + graph.width * x, y: graph.midY - graph.height * 0.47 * y)
                if index == 0 { trace.move(to: vertex) } else { trace.addLine(to: vertex) }
            }
        }
        let beam = Gradient(stops: [
            .init(color: cyan.opacity(0.18), location: 0),
            .init(color: cyan, location: 0.23),
            .init(color: blue, location: 0.55),
            .init(color: violet, location: 0.83),
            .init(color: violet.opacity(0.18), location: 1)
        ])
        var bloom = context
        bloom.opacity = 0.26 + 0.26 * motion.pulse
        bloom.addFilter(.blur(radius: 5))
        bloom.stroke(trace, with: .linearGradient(beam, startPoint: left, endPoint: right), lineWidth: 11)
        context.stroke(trace, with: .linearGradient(beam, startPoint: left, endPoint: right),
                       style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
        context.stroke(trace, with: .linearGradient(
            Gradient(colors: [.clear, .white.opacity(0.76), .clear]), startPoint: left, endPoint: right
        ), style: StrokeStyle(lineWidth: 0.65, lineCap: .round, lineJoin: .round))
    }

    private func classicColour(_ ink: Ink, hue: Double, saturation: Double, daylight: Double) -> Color {
        let family = ink.palette.map(hue: hue, saturation: saturation)
        return Color(hue: family.hue, saturation: family.saturation,
                     brightness: ink.mood == .night ? 0.96 : daylight)
    }
}
