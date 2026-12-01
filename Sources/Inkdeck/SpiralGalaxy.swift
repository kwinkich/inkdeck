import SwiftUI

enum SpiralGalaxy {
    private struct Star {
        let x: Double
        let y: Double
    }

    private struct Band {
        let opacity: Double
        let size: Double
        var stars: [Star] = []
    }

    private static let field: (bands: [Band], accents: [Star]) = {
        var bands = [Band(opacity: 0.17, size: 0.9),
                     Band(opacity: 0.29, size: 1.1),
                     Band(opacity: 0.47, size: 1.3),
                     Band(opacity: 0.64, size: 1.35)]
        var accents: [Star] = []
        var seed: UInt64 = 5049337
        func sample() -> Double {
            seed = seed &* 2862933555777941757 &+ 3037000493
            return Double(seed >> 40) / 16_777_216
        }
        func star(_ distance: Double, _ angle: Double) -> Star {
            Star(x: distance * cos(angle), y: distance * sin(angle))
        }

        // Two spiral arms, with denser stars down each arm's spine.
        for index in 0..<1_120 {
            let distance = 0.10 + 0.92 * sample()
            let scatter = (sample() + sample() - 1) * (0.27 + distance * 0.40)
            let angle = Double(index % 2) * .pi + 3.7 * log1p(2.1 * distance) + scatter
            let point = star(distance, angle)
            let brightness = sample() - 0.5 * distance - abs(scatter)
            bands[brightness > 0.60 ? 2 : brightness > 0.14 ? 1 : 0].stars.append(point)
            if brightness > 0.43 && index.isMultiple(of: 3) { accents.append(point) }
        }

        for _ in 0..<280 {
            let distance = 0.21 * pow(sample(), 0.85)
            let point = star(distance, sample() * 2 * .pi)
            bands[distance < 0.075 ? 3 : distance < 0.13 ? 2 : 1].stars.append(point)
        }
        for _ in 0..<140 {
            bands[0].stars.append(star(sqrt(sample()) * 1.06, sample() * 2 * .pi))
        }
        return (bands, accents)
    }()

    static func draw(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let radius = min(size.width * 0.61, size.height * 0.93)
        let center = CGPoint(x: size.width * 0.55, y: size.height * 0.52)
        let cosine = cos(time * 0.15 - 0.60)
        let sine = sin(time * 0.15 - 0.60)

        func project(_ star: Star) -> CGPoint {
            let x = (cosine * star.x - sine * star.y) * radius
            let y = (sine * star.x + cosine * star.y) * radius * 0.70
            return CGPoint(x: center.x + x + 0.21 * y, y: center.y + y - 0.14 * x)
        }

        // Batch the dense dust into four fills; only larger stars need text drawing.
        for band in field.bands {
            var dust = Path()
            for star in band.stars {
                let point = project(star)
                dust.addRect(CGRect(x: point.x.rounded(), y: point.y.rounded(), width: band.size, height: band.size))
            }
            context.fill(dust, with: .color(.white.opacity(band.opacity)))
        }
        var accents = context
        accents.opacity = 0.34
        let small = accents.resolve(Text("+").font(.system(size: 7, design: .monospaced)).foregroundStyle(.white))
        let large = accents.resolve(Text("*").font(.system(size: 9, design: .monospaced)).foregroundStyle(.white))
        for (index, star) in field.accents.enumerated() {
            accents.draw(index.isMultiple(of: 7) ? large : small, at: project(star))
        }
    }
}
