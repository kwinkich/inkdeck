import SwiftUI

struct NoteMapLayout: Equatable {
    let rows: Int
    let units: Int
    let notes: [ReaderNote]

    struct Marker: Identifiable {
        let id: Int
        let notes: [ReaderNote]
    }

    var markers: [Marker] {
        guard rows > 0 else { return [] }
        var grouped: [Int: [ReaderNote]] = [:]
        for note in notes {
            let row = Int(note.position.fraction(in: units) * Double(rows - 1) + 0.5)
            grouped[row, default: []].append(note)
        }
        return grouped.keys.sorted().map { Marker(id: $0, notes: grouped[$0] ?? []) }
    }
}

struct NoteMap: View {
    let book: Book
    let notes: [ReaderNote]
    let position: ReadingPosition
    let selected: UUID?
    let open: (ReaderNote) -> Void
    @State private var markers: [NoteMapLayout.Marker] = []

    private let inset = 11.0
    private let markSpace = 15.0

    var body: some View {
        GeometryReader { geometry in
            let height = max(0, geometry.size.height - 2 * inset)
            let rows = max(1, Int(height / markSpace) + 1)
            let layout = NoteMapLayout(rows: rows, units: book.units, notes: notes)
            let trackX = geometry.size.width / 2 + 2
            ZStack(alignment: .topLeading) {
                Rectangle().fill(DeckColor.rule)
                    .frame(width: 1, height: height)
                    .position(x: trackX, y: inset + height / 2)
                    .accessibilityHidden(true)
                ForEach(markers) { marker in
                    markerControl(marker)
                        .position(x: trackX, y: inset + (rows == 1 ? height / 2 : height * Double(marker.id) / Double(rows - 1)))
                }
                Text(">")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DeckColor.type)
                    .position(x: 4, y: inset + height * position.fraction(in: book.units))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: layout, initial: true) { _, value in markers = value.markers }
        }
        .frame(width: 27)
        .background(DeckColor.panel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("Карта заметок"))
    }

    @ViewBuilder
    private func markerControl(_ marker: NoteMapLayout.Marker) -> some View {
        if let note = marker.notes.first {
            if marker.notes.count == 1 {
                Button { open(note) } label: { tick(marker) }
                    .buttonStyle(.plain)
                    .help(caption(note))
                    .accessibilityLabel(caption(note))
                    .accessibilityAddTraits(note.id == selected ? .isSelected : [])
            } else {
                Menu {
                    ForEach(marker.notes) { entry in
                        Button(caption(entry)) { open(entry) }
                    }
                } label: { tick(marker) }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 20, height: 14)
                .help(L10n.text("%@ заметки рядом", String(describing: marker.notes.count)))
                .accessibilityLabel(L10n.text("%@ заметки рядом", String(describing: marker.notes.count)))
            }
        }
    }

    private func tick(_ marker: NoteMapLayout.Marker) -> some View {
        let active = marker.notes.contains { $0.id == selected }
        let colors = Array(marker.notes.prefix(3)).map { $0.highlight?.swatch ?? DeckColor.muted }
        return HStack(spacing: 1) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Rectangle().fill(color)
            }
        }
        .frame(width: active ? 12 : 9, height: active ? 4 : 3)
        .overlay {
            if active { Rectangle().strokeBorder(DeckColor.type.opacity(0.7)) }
        }
        .frame(width: 19, height: 14)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }

    private func caption(_ note: ReaderNote) -> String {
        let content = note.text.isEmpty ? note.quote : note.text
        let snippet = content.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(85)
        return "\(book.label(for: note.position)) — \(snippet)"
    }
}
