import SwiftUI

enum WeatherCanvas {
    private struct Spark {
        let side: Double
        let x: Double
        let y: Double
        let depth: Double
        let phase: Double
    }

    private static let sparks: [Spark] = {
        var random = PatternRandom("Inkdeck weather")
        return (0..<100).map { index in
            Spark(side: index.isMultiple(of: 2) ? 1 : -1, x: random.next(), y: random.next(),
                  depth: random.next(), phase: random.next())
        }
    }()

    private static func glyphs(_ characters: [String], in context: GraphicsContext, size: Double = 10)
        -> [GraphicsContext.ResolvedText] {
        characters.map { context.resolve(Text($0).font(.system(size: size, design: .monospaced)).foregroundStyle(.white)) }
    }

    static func rain(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let glyph = glyphs(["|", ":", ".", "o"], in: context)
        let count = min(sparks.count, max(30, Int(size.width * size.height / 8_000)))
        var draw = context
        for drop in sparks.prefix(count) {
            let period = 2.8 + drop.depth * 3.2
            let cycle = (time / period + drop.phase).truncatingRemainder(dividingBy: 1)
            let edge = 6 + drop.x * drop.x * min(180, size.width * 0.27)
            let x = drop.side > 0 ? edge : size.width - edge
            let floor = size.height * (0.76 + drop.y * 0.19)
            if cycle < 0.83 {
                let y = floor * cycle / 0.83
                draw.opacity = 0.18 + 0.22 * drop.depth
                draw.draw(glyph[drop.depth > 0.5 ? 0 : 1], at: CGPoint(x: x, y: y))
                draw.opacity *= 0.50
                draw.draw(glyph[1], at: CGPoint(x: x, y: y - 10))
            } else {
                let age = (cycle - 0.83) / 0.17
                let radius = 4 + 19 * age
                draw.opacity = 0.3 * (1 - age)
                draw.draw(glyph[age < 0.35 ? 3 : 2], at: CGPoint(x: x, y: floor))
                draw.draw(glyph[2], at: CGPoint(x: x - radius, y: floor + 1))
                draw.draw(glyph[2], at: CGPoint(x: x + radius, y: floor + 1))
            }
        }
    }

    static func fireflies(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let glyph = glyphs([".", "·", "*"], in: context, size: 12)
        var draw = context
        let count = min(54, max(20, Int(size.width * size.height / 22_000)))
        for fly in sparks.prefix(count) {
            let phase = fly.phase * 2 * .pi
            let pulse = pow(0.5 + 0.5 * sin(time * (0.5 + fly.depth) + phase), 3)
            let edge = 8 + fly.x * fly.x * min(150, size.width * 0.21)
            let x = fly.side > 0 ? edge : size.width - edge
            let drift = time * (0.20 + fly.depth * 0.12) + phase
            draw.opacity = 0.09 + pulse * 0.46
            let point = CGPoint(x: x + 7 * sin(drift), y: size.height * fly.y + 13 * cos(drift))
            draw.draw(glyph[pulse > 0.77 ? 2 : pulse > 0.25 ? 1 : 0], at: point)
        }
    }

    static func terrain(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let glyph = glyphs(["_", "/", "\\"], in: context, size: 9)
        let step = 8.0
        var occupied = Set<SIMD2<Int>>()
        var draw = context
        for hill in 0..<2 {
            let center = CGPoint(x: size.width * (hill == 0 ? 0.13 : 0.80),
                                 y: size.height * (hill == 0 ? 0.63 : 0.29))
            for ridge in 1...8 {
                let radius = (Double(ridge) * 0.046 + 0.016) * max(size.width, size.height)
                let samples = min(145, max(24, Int(radius * 0.69)))
                let phase = time * 0.11 + Double(hill) * 2
                func point(_ angle: Double) -> CGPoint {
                    let outline = radius * (1 + 0.15 * sin(3 * angle + phase) + 0.08 * cos(5 * angle - phase))
                    return CGPoint(x: center.x + outline * cos(angle), y: center.y + outline * sin(angle) * 0.53)
                }
                draw.opacity = 0.25 - Double(ridge) * 0.014
                for index in 0..<samples {
                    let angle = Double(index) * 2 * .pi / Double(samples)
                    let current = point(angle)
                    guard current.x >= 0, current.y >= 0, current.x < size.width, current.y < size.height else { continue }
                    let cell = SIMD2(Int(current.x / step), Int(current.y / step))
                    guard occupied.insert(cell).inserted else { continue }
                    let next = point(angle + 0.025)
                    let dx = next.x - current.x, dy = next.y - current.y
                    let symbol = abs(dx) > 1.6 * abs(dy) ? 0 : dx * dy < 0 ? 1 : 2
                    draw.draw(glyph[symbol], at: CGPoint(x: Double(cell.x) * step + step / 2,
                                                         y: Double(cell.y) * step + step / 2))
                }
            }
        }
    }
}
