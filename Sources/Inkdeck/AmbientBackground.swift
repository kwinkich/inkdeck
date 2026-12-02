import SwiftUI

enum BackgroundStyle: String, CaseIterable, Identifiable {
    static let storageKey = "appearance.background"
    static let intensityKey = "appearance.backgroundIntensity"

    case none, snow, stars, galaxy, rain, terrain, fireflies

    var id: Self { self }

    var title: String {
        switch self {
        case .none: return L10n.text("Без анимации")
        case .snow: return L10n.text("ASCII-снег")
        case .stars: return L10n.text("Звёзды")
        case .galaxy: return L10n.text("Галактика")
        case .rain: return L10n.text("Дождь по стеклу")
        case .terrain: return L10n.text("Топографическая карта")
        case .fireflies: return L10n.text("Светлячки")
        }
    }
}

enum BackgroundRate: Int, CaseIterable, Identifiable {
    static let storageKey = "appearance.backgroundFPS"

    case fps30 = 30, fps60 = 60, fps120 = 120

    var id: Self { self }
    var interval: TimeInterval { 1 / Double(rawValue) }
}

struct AmbientBackground: View {
    let style: BackgroundStyle
    @AppStorage(BackgroundRate.storageKey) private var rate: BackgroundRate = .fps30
    @AppStorage(BackgroundStyle.intensityKey) private var intensity = 1.0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DeckColor.ink
            .overlay {
                if style != .none, intensity > 0 {
                    if reduceMotion {
                        BackgroundCanvas(style: style, time: 0, intensity: intensity)
                    } else {
                        let interval = style == .terrain ? max(rate.interval, 1.0 / 20) : rate.interval
                        TimelineView(.animation(minimumInterval: interval, paused: scenePhase != .active)) { frame in
                            BackgroundCanvas(style: style, time: frame.date.timeIntervalSinceReferenceDate, intensity: intensity)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct BackgroundCanvas: View {
    let style: BackgroundStyle
    let time: TimeInterval
    var intensity = 1.0

    var body: some View {
        if intensity >= 1 {
            field
        } else if intensity > 0 {
            let center = max(0, (intensity - 0.30) / 0.70)
            field
                .mask {
                    LinearGradient(stops: [
                        .init(color: .white, location: 0),
                        .init(color: .white.opacity(center), location: 0.31),
                        .init(color: .white.opacity(center), location: 0.69),
                        .init(color: .white, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .opacity(intensity)
        }
    }

    private var field: some View {
        Canvas { context, size in
            guard style != .none, size.width > 0, size.height > 0 else { return }
            switch style {
            case .none: break
            case .galaxy: SpiralGalaxy.draw(in: context, size: size, time: time)
            case .rain: WeatherCanvas.rain(in: context, size: size, time: time)
            case .terrain: WeatherCanvas.terrain(in: context, size: size, time: time)
            case .fireflies: WeatherCanvas.fireflies(in: context, size: size, time: time)
            case .snow, .stars: drawParticles(in: context, size: size)
            }
        }
        .clipped()
    }

    private func drawParticles(in context: GraphicsContext, size: CGSize) {
        let glyphs = Self.characters.map { character in
            context.resolve(Text(character).font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white))
        }
        let sampleCount = min(Self.particles.count, max(35, Int(size.width * size.height / 5_000)))
        var drawing = context
        for particle in Self.particles.prefix(sampleCount) {
            let point: CGPoint
            if style == .snow {
                let drift = sin(time * 0.4 + particle.phase) * (8 + 15 * particle.depth)
                let fall = (particle.y * size.height + time * (12 + 32 * particle.depth))
                    .truncatingRemainder(dividingBy: size.height)
                point = CGPoint(x: particle.x * size.width + drift, y: fall)
                drawing.opacity = 0.11 + 0.2 * particle.depth
            } else {
                let twinkle = 0.5 + 0.5 * sin(time * (0.65 + particle.depth) + particle.phase)
                point = CGPoint(x: particle.x * size.width, y: particle.y * size.height)
                drawing.opacity = 0.09 + particle.depth * (0.08 + 0.19 * twinkle)
            }
            drawing.draw(glyphs[particle.glyph], at: point)
        }
    }

    private struct Particle {
        let x: Double
        let y: Double
        let depth: Double
        let phase: Double
        let glyph: Int
    }

    private static let characters = [".", "+", "*"]
    private static let particles: [Particle] = {
        var seed: UInt64 = 9731012
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / Double(1 << 24)
        }
        return (0..<210).map { _ in
            let x = next(), y = next(), depth = next(), phase = next() * 2 * Double.pi
            let glyph = depth > 0.87 ? 2 : depth > 0.60 ? 1 : 0
            return Particle(x: x, y: y, depth: depth, phase: phase, glyph: glyph)
        }
    }()
}
