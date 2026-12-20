import SwiftUI
import NarplayerCore
import simd

extension AudioVisual {
    /// A cut-glass sculpture with rotating facets and light that spills through on a hit.
    func prism(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.095, 0.14, 0.96), ink.atmosphere(0.67, 0.22, 0.83))
        let side = min(size.width, size.height)
        let phase = motion.drift * 0.28 + 0.58
        let center = point(size, 0.50, 0.48)
        let colors = [ink.color(0.46, 0.57, 0.77), ink.blue, ink.lilac, ink.rose, ink.gold]
        let projector = SculptureProjection(
            origin: center, scale: side * (0.32 + 0.027 * motion.level + 0.024 * motion.pulse),
            yaw: phase, pitch: 0.15 + 0.09 * sin(phase * 0.60), roll: -0.22
        )
        let light = point(size, 0.35 + 0.08 * sin(phase * 0.52), 0.31)
        glow(context, light, side * 0.74, ink.mist, 0.55)
        glow(context, point(size, 0.66, 0.58), side * 0.57, ink.rose, 0.21 + 0.16 * motion.pulse)

        // The beam fans across the backdrop as the prism turns.
        let fanAngle = 0.27 * sin(phase) - 0.15 * motion.pulse
        for (index, color) in colors.enumerated() {
            let offset = Double(index) - 2
            let reach = side * (0.66 + 0.16 * motion.level)
            let end = CGPoint(x: center.x + reach, y: center.y + reach * (fanAngle + offset * 0.051))
            let breadth = side * (0.022 + 0.023 * motion.pulse)
            var ray = Path()
            ray.move(to: center)
            ray.addQuadCurve(to: CGPoint(x: end.x, y: end.y - breadth),
                             control: CGPoint(x: center.x + reach * 0.38, y: center.y + offset * side * 0.020))
            ray.addLine(to: CGPoint(x: end.x, y: end.y + breadth))
            ray.addQuadCurve(to: center,
                             control: CGPoint(x: center.x + reach * 0.48, y: center.y + offset * side * 0.032))
            ray.closeSubpath()
            context.fill(ray, with: .linearGradient(
                Gradient(colors: [.clear, color.opacity(0.33 + 0.22 * motion.pulse), .clear]),
                startPoint: center, endPoint: end
            ))
        }

        let vertices = Self.prismMesh.vertices.map(projector.rotate)
        let facets = Self.prismMesh.triangles.sorted { first, second in
            vertices[first.x].z + vertices[first.y].z + vertices[first.z].z
                < vertices[second.x].z + vertices[second.y].z + vertices[second.z].z
        }
        let lamp = simd_normalize(SIMD3<Double>(-0.64, -0.76, 0.92))
        for triangle in facets {
            let a = vertices[triangle.x], b = vertices[triangle.y], c = vertices[triangle.z]
            let cross = simd_normalize(simd_cross(b - a, c - a))
            let normal = simd_dot(cross, a + b + c) < 0 ? -cross : cross
            let facing = max(0, normal.z)
            let light = max(0, simd_dot(normal, lamp))
            let pa = projector.screen(a), pb = projector.screen(b), pc = projector.screen(c)
            let color = colors[(triangle.x / 2 + triangle.z) % colors.count]
            let gleam = pow(light, 4) * (0.18 + 0.32 * motion.pulse)
            var facet = Path()
            facet.move(to: pa)
            facet.addLine(to: pb)
            facet.addLine(to: pc)
            facet.closeSubpath()
            let stops = Gradient(colors: [
                ink.mist.opacity(0.20 + light * 0.53 + gleam * 0.41),
                color.opacity(0.10 + light * 0.22 + gleam),
                ink.shade(0.64, 0.44, 0.46).opacity(0.14 + 0.43 * facing),
                color.opacity(0.17 + facing * 0.23)
            ])
            // Keep each reflection continuous as the topmost vertex changes during a turn.
            let axis = CGVector(dx: 0.21 + 0.45 * normal.x, dy: 1)
            let projections = [pa, pb, pc].map { $0.x * axis.dx + $0.y * axis.dy }
            func alongAxis(_ distance: CGFloat) -> CGPoint {
                let t = distance / (axis.dx * axis.dx + axis.dy * axis.dy)
                return CGPoint(x: axis.dx * t, y: axis.dy * t)
            }
            let low = alongAxis(projections.min() ?? 0)
            let high = alongAxis(projections.max() ?? 0)
            context.fill(facet, with: .linearGradient(stops, startPoint: low, endPoint: high))
            let edge = ink.mist.opacity(0.20 + 0.24 * facing + 0.29 * light + gleam * 0.35)
            context.stroke(facet, with: .color(edge), lineWidth: 0.75)
            if (triangle.x + triangle.y + triangle.z).isMultiple(of: 3) {
                let highlight = CGPoint(x: (pa.x + pb.x + pc.x) / 3, y: (pa.y + pb.y + pc.y) / 3)
                var glass = context
                glass.clip(to: facet)
                glow(glass, highlight, side * 0.18, color, (0.23 + 0.52 * gleam) * facing)
            }
        }

        // A faint pool underneath anchors the slowly turning object in space.
        var floor = context
        let reflection = point(size, 0.51, 0.84)
        floor.translateBy(x: reflection.x, y: reflection.y)
        floor.scaleBy(x: 1, y: 0.19)
        glow(floor, .zero, side * (0.43 + 0.09 * motion.pulse), ink.shade(0.68, 0.38, 0.46), 0.34)
    }

    private static let prismMesh: (vertices: [SIMD3<Double>], triangles: [SIMD3<Int>]) = {
        let rings: [(height: Double, radius: Double, twist: Double)] = [
            (-0.94, 0.29, 0.5), (-0.43, 0.64, 0.0), (0.33, 0.68, 0.46), (0.90, 0.23, 0.0)
        ]
        let sides = 6
        var vertices: [SIMD3<Double>] = []
        for ring in rings {
            for side in 0..<sides {
                let angle = (Double(side) + ring.twist) * 2 * .pi / Double(sides)
                vertices.append(SIMD3(ring.radius * cos(angle), ring.height, ring.radius * sin(angle)))
            }
        }
        var triangles: [SIMD3<Int>] = []
        for row in 0..<(rings.count - 1) {
            for side in 0..<sides {
                let next = (side + 1) % sides
                let upper = row * sides, lower = upper + sides
                triangles.append(SIMD3(upper + side, upper + next, lower + side))
                triangles.append(SIMD3(upper + next, lower + next, lower + side))
            }
        }
        for cap in [0, (rings.count - 1) * sides] {
            for side in 1..<(sides - 1) {
                triangles.append(SIMD3(cap, cap + side, cap + side + 1))
            }
        }
        return (vertices, triangles)
    }()

    /// A suspended knot of flowing light. Accents widen the field and lengthen the particle trails.
    func flux(_ context: GraphicsContext, _ size: CGSize, _ ink: Ink, _ motion: Rhythm.Motion) {
        background(context, size, ink.atmosphere(0.45, 0.13, 0.94), ink.atmosphere(0.54, 0.22, 0.82))
        let side = min(size.width, size.height)
        let phase = motion.drift
        let center = point(size, 0.50, 0.45)
        let projector = SculptureProjection(
            origin: center, scale: side * (0.31 + 0.039 * motion.level + 0.021 * motion.pulse),
            yaw: -0.25 + 0.30 * sin(phase * 0.12), pitch: 0.40 + 0.18 * cos(phase * 0.13),
            roll: -0.28 + phase * 0.072
        )
        let colors = [
            ink.color(0.44, 0.59, 0.58), ink.color(0.57, 0.59, 0.61), ink.color(0.74, 0.55, 0.67),
            ink.color(0.98, 0.51, 0.73), ink.color(0.09, 0.60, 0.79)
        ]
        glow(context, point(size, 0.35, 0.42), side * 0.66, ink.mist, 0.55 + 0.11 * motion.level)
        glow(context, point(size, 0.61, 0.54), side * 0.49, ink.aqua, 0.35 + 0.13 * motion.pulse)
        var floor = context
        let foot = point(size, 0.51, 0.83)
        floor.translateBy(x: foot.x, y: foot.y)
        floor.scaleBy(x: 1, y: 0.17)
        glow(floor, .zero, side * 0.48, ink.shade(0.56, 0.34, 0.45), 0.23)

        // Each strand traces the same closed knot with a slightly different radius and twist.
        func knot(_ angle: Double, lane: Double) -> SIMD3<Double> {
            let cross = 3 * angle + phase * 0.28
            let twist = cross + lane * (1.45 + 0.9 * motion.pulse)
            let coil = 0.27 + 0.075 * motion.level
            let radius = 0.79 + coil * cos(twist) + lane * 0.12
            let orbit = 2 * angle
            return projector.rotate(SIMD3(radius * cos(orbit), radius * sin(orbit), coil * 1.24 * sin(twist)))
        }

        let strandCount = 14
        let samples = 144
        var foreground: [(path: Path, color: Color, width: Double)] = []
        var previousStrand: [CGPoint] = []
        let gleam = 0.47 + 0.16 * sin(phase * 0.40)
        let start = point(size, 0.18, 0.18), end = point(size, 0.84, 0.74)
        for index in 0..<strandCount {
            let lane = Double(index) / Double(strandCount - 1) - 0.5
            let color = colors[index * colors.count / strandCount]
            var back = Path()
            var front = Path()
            var previous = knot(0, lane: lane)
            var strand = [projector.screen(previous)]
            var film = Path()
            var wasInFront: Bool?
            for i in 1...samples {
                let next = knot(Double(i) * 2 * .pi / Double(samples), lane: lane)
                let to = projector.screen(next)
                if !previousStrand.isEmpty {
                    // Give each projected strip the same winding so overlaps stay translucent.
                    let a = previousStrand[i - 1], b = previousStrand[i], c = strand[i - 1]
                    let clockwise = (b.x - a.x) * (c.y - a.y) > (b.y - a.y) * (c.x - a.x)
                    film.move(to: a)
                    film.addLine(to: clockwise ? b : c)
                    film.addLine(to: to)
                    film.addLine(to: clockwise ? c : b)
                    film.closeSubpath()
                }
                strand.append(to)
                let inFront = next.z + previous.z > 0
                if inFront {
                    if wasInFront != true { front.move(to: projector.screen(previous)) }
                    front.addLine(to: to)
                } else {
                    if wasInFront != false { back.move(to: projector.screen(previous)) }
                    back.addLine(to: to)
                }
                previous = next
                wasInFront = inFront
            }
            // The film between adjacent wires keeps the knot legible as the strands cross.
            if !film.isEmpty {
                context.fill(film, with: .linearGradient(
                    Gradient(stops: [
                        .init(color: color.opacity(0.34), location: 0),
                        .init(color: color.opacity(0.23), location: gleam - 0.16),
                        .init(color: ink.mist.opacity(0.45), location: gleam),
                        .init(color: color.opacity(0.31), location: gleam + 0.21),
                        .init(color: color.opacity(0.14), location: 1)
                    ]), startPoint: start, endPoint: end
                ))
            }
            previousStrand = strand
            context.stroke(back, with: .color(color.opacity(0.31 + 0.14 * motion.level)), lineWidth: 0.85)
            foreground.append((front, color, index == 0 || index == strandCount - 1 ? 1.45 : 0.95))
        }
        for strand in foreground {
            context.stroke(strand.path, with: .linearGradient(
                Gradient(stops: [
                    .init(color: strand.color.opacity(0.48), location: 0),
                    .init(color: strand.color.opacity(0.76 + 0.20 * motion.pulse), location: gleam - 0.16),
                    .init(color: ink.mist.opacity(0.85), location: gleam),
                    .init(color: strand.color.opacity(0.69), location: gleam + 0.21)
                ]),
                startPoint: start, endPoint: end
            ), lineWidth: strand.width)
        }

        for spark in 0..<46 {
            let lane = seeded(spark, 24) - 0.5
            let angle = seeded(spark, 25) * 2 * .pi + phase * (0.22 + 0.19 * seeded(spark, 26))
            let point = knot(angle, lane: lane)
            let head = projector.screen(point)
            let tailLength = 0.018 + 0.052 * motion.level + 0.084 * motion.pulse
            let tail = projector.screen(knot(angle - tailLength, lane: lane))
            let brightness = (0.30 + 0.34 * seeded(spark, 27) + 0.23 * motion.pulse) * (point.z > 0 ? 1 : 0.62)
            let color = colors[spark % colors.count]
            var trail = Path()
            trail.move(to: tail)
            trail.addQuadCurve(to: head, control: projector.screen(knot(angle - tailLength / 2, lane: lane)))
            context.stroke(trail, with: .linearGradient(
                Gradient(colors: [.clear, color.opacity(brightness), ink.mist.opacity(brightness)]), startPoint: tail, endPoint: head
            ), style: StrokeStyle(lineWidth: 1.1 + 0.9 * motion.pulse, lineCap: .round))
            if spark.isMultiple(of: 4) {
                glow(context, head, side * 0.022, color, brightness * 0.38)
            }
        }
    }
}

/// A small perspective camera shared by the two spatial scenes.
private struct SculptureProjection {
    let origin: CGPoint
    let scale: Double
    private let cy: Double, sy: Double, cp: Double, sp: Double, cr: Double, sr: Double

    init(origin: CGPoint, scale: Double, yaw: Double, pitch: Double, roll: Double) {
        self.origin = origin
        self.scale = scale
        cy = cos(yaw); sy = sin(yaw)
        cp = cos(pitch); sp = sin(pitch)
        cr = cos(roll); sr = sin(roll)
    }

    func rotate(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let x = cy * p.x + sy * p.z
        let depth = cy * p.z - sy * p.x
        let y = cp * p.y - sp * depth
        return SIMD3(cr * x - sr * y, sr * x + cr * y, cp * depth + sp * p.y)
    }

    func screen(_ p: SIMD3<Double>) -> CGPoint {
        let zoom = scale / (1 - 0.20 * p.z)
        return CGPoint(x: origin.x + p.x * zoom, y: origin.y + p.y * zoom)
    }
}
