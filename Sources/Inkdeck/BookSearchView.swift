import SwiftUI

struct BookSearchView: View {
    let book: Book
    let directory: URL
    var open: (BookTextSearch.Hit) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searchedQuery: String?
    @State private var hits: [BookTextSearch.Hit] = []
    @State private var selected = 0

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var currentHits: [BookTextSearch.Hit] { searchedQuery == term ? hits : [] }
    private var activeHit: BookTextSearch.Hit? { currentHits.indices.contains(selected) ? currentHits[selected] : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(">").accessibilityHidden(true)
                SearchInput(text: $query, move: move, submit: submit, cancel: { dismiss() },
                            placeholder: L10n.text("Слово или фраза"), label: L10n.text("Поиск по тексту книги"))
                    .frame(height: 27)
                Text("⌘F").accessibilityHidden(true)
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundStyle(DeckColor.muted)
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            Rectangle().fill(DeckColor.rule).frame(height: 1)

            if currentHits.isEmpty {
                Text(status)
                    .foregroundStyle(DeckColor.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(currentHits.enumerated()), id: \.element.id) { row, hit in
                                Button { open(hit) } label: { result(hit, selected: row == selected) }
                                    .buttonStyle(.plain)
                                    .id(hit.id)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: activeHit?.id) { _, id in if let id { scroll.scrollTo(id) } }
                }
            }
            HStack {
                Text(currentHits.count == BookTextSearch.limit ? L10n.text("Первые %@ совпадений", String(describing: BookTextSearch.limit)) :
                        L10n.text("↑↓ выбрать   ↵ перейти"))
                Spacer()
                Button(L10n.text("Esc закрыть")) { dismiss() }.buttonStyle(.plain)
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(DeckColor.muted)
            .padding(12)
            .overlay(alignment: .top) { Rectangle().fill(DeckColor.rule).frame(height: 1) }
        }
        .frame(width: 560, height: 370)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.ink)
        .task(id: term) {
            let term = term
            guard !term.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            let task = Task.detached(priority: .userInitiated) { BookTextSearch.find(term, in: book, directory: directory) }
            let results = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard !Task.isCancelled else { return }
            selected = 0
            hits = results
            searchedQuery = term
        }
    }

    private var status: String {
        if term.isEmpty { return L10n.text("Введи слово или фразу.") }
        if searchedQuery != term { return L10n.text("Ищу по всей книге…") }
        return book.format == .pdf ? L10n.text("Совпадений нет. Поиск работает по текстовому слою PDF.") : L10n.text("Совпадений нет.")
    }

    private func result(_ hit: BookTextSearch.Hit, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(book.label(for: hit.position))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(DeckColor.muted)
                .lineLimit(1)
            Text(hit.excerpt).font(.system(size: 13, design: .serif)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(selected ? DeckColor.panel : DeckColor.ink)
        .overlay(alignment: .leading) { Rectangle().fill(selected ? DeckColor.type : .clear).frame(width: 2) }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func move(_ step: Int) {
        guard !currentHits.isEmpty else { return }
        selected = (selected + step + currentHits.count) % currentHits.count
    }

    private func submit() {
        if let activeHit { open(activeHit) }
    }
}
