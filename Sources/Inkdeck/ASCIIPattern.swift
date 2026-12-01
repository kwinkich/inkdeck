import SwiftUI

struct PatternRandom {
    private var state: UInt64

    init(_ seed: String) {
        state = seed.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return Double((value ^ (value >> 31)) >> 40) / 16_777_216
    }
}

enum Bookplate {
    static func stamp(for book: Book) -> String {
        var random = PatternRandom("\(book.title)\n\(book.author)\n\(book.fingerprint)")
        let petals = 2 + floor(random.next() * 5)
        let phase = random.next() * 2 * .pi
        let shift = (random.next() - 0.5) * 0.28
        let border = "+-----------------+"
        let lines = (-4...4).map { row in
            let cells = (-8...8).map { column -> String in
                let x = Double(column) / 8 - shift
                let y = Double(row) / 4
                let angle = atan2(y, x)
                let distance = hypot(x, y)
                let edge = 0.65 + 0.17 * cos(petals * angle + phase)
                let grain = random.next()
                if abs(distance - edge) < 0.12 { return grain > 0.6 ? "+" : ":" }
                if distance < edge * 0.9, grain > 0.42 { return grain > 0.9 ? "*" : "." }
                if distance > edge, grain > 0.95 { return "." }
                return " "
            }
            return "|" + cells.joined() + "|"
        }
        return ([border] + lines + [border]).joined(separator: "\n")
    }
}

struct CollectionConstellation: View {
    let id: UUID
    var miniature = false

    private var points: [CGPoint] {
        var random = PatternRandom(id.uuidString)
        return (0..<7).map { index in
            CGPoint(x: 0.09 + Double(index) * 0.136, y: 0.14 + random.next() * 0.72)
        }
    }

    var body: some View {
        Canvas { context, size in
            let stars = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            var links = Path()
            links.addLines(stars)
            links.move(to: stars[1])
            links.addLine(to: stars[4])
            context.stroke(links, with: .color(DeckColor.muted.opacity(0.65)),
                           style: StrokeStyle(lineWidth: miniature ? 0.6 : 1, dash: miniature ? [] : [2, 5]))
            let small = context.resolve(Text(".").font(.system(size: miniature ? 8 : 17, design: .monospaced)))
            let large = context.resolve(Text("+").font(.system(size: miniature ? 7 : 12, design: .monospaced)))
            for (index, point) in stars.enumerated() {
                context.draw(index.isMultiple(of: 3) ? large : small, at: point)
            }
        }
        .foregroundStyle(DeckColor.type)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
