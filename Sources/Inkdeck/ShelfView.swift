import AppKit
import SwiftUI

enum DeckColor {
    static let ink = Color(white: 0.045)
    static let panel = Color(white: 0.085)
    static let rule = Color(white: 0.26)
    static let type = Color(white: 0.95)
    static let muted = Color(white: 0.68)
    static let paper = Color(white: 0.94)
}

struct DeckButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var strong = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            Text("[").accessibilityHidden(true)
            configuration.label.layoutPriority(1)
            Text("]").accessibilityHidden(true)
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .foregroundStyle(strong ? DeckColor.ink : DeckColor.type)
        .background(strong ? DeckColor.type : configuration.isPressed ? DeckColor.rule : DeckColor.panel)
        .overlay(Rectangle().strokeBorder(strong ? DeckColor.type : DeckColor.rule, lineWidth: 1))
        .opacity(!isEnabled ? 0.43 : configuration.isPressed ? 0.79 : 1)
    }
}

struct ShelfView: View {
    @ObservedObject var library: LibraryStore
    var showSearch: (() -> Void)? = nil
    var lastBook: UUID? = nil
    var open: (UUID) -> Void
    @State private var search = ""
    @State private var inProgressOnly = false
    @State private var targeted = false
    @State private var editing: Book?
    @State private var editingCollection: CollectionEdit?
    @State private var deletingCollection: BookCollection?
    @State private var revealedCollection: UUID?
    @State private var revealOpacity = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("shelfCollectionID") private var collectionID = ""
    @FocusState private var searchFocused: Bool

    private var lastOpened: Book? { library.books.first { $0.id == lastBook } }
    private var selectedCollection: BookCollection? {
        library.collections.first { $0.id.uuidString == collectionID }
    }

    private var matches: [Book] {
        let members = selectedCollection?.books
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.books.filter { book in
            if let members, !members.contains(book.id) { return false }
            if inProgressOnly {
                guard let position = library.savedPosition(for: book),
                      position.unit < book.units - 1 || (book.format != .pdf && position.unitProgress < 1)
                else { return false }
            }
            return query.isEmpty || [book.title, book.author, book.year, book.format.rawValue].contains {
                $0.localizedStandardContains(query)
            }
        }
    }

    private var noMatches: String {
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "На полке нет книг по этому запросу." }
        if let collection = selectedCollection, collection.books.isEmpty {
            return "В коллекции пока нет книг. Выбери «Все книги», затем добавь книгу через правый клик."
        }
        return inProgressOnly ? "Нет книг в процессе чтения." : "В коллекции пока нет книг."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(DeckColor.rule).frame(height: 1)
            readingShelf
            if library.books.isEmpty {
                emptyShelf
            } else if matches.isEmpty {
                Text(noMatches)
                     .foregroundStyle(DeckColor.muted)
                     .multilineTextAlignment(.center)
                     .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 144, maximum: 204), spacing: 24, alignment: .top)],
                              alignment: .leading, spacing: 28) {
                        ForEach(matches) { book in
                            Button { open(book.id) } label: {
                                BookTile(book: book, directory: library.directory(for: book),
                                         position: library.savedPosition(for: book))
                            }
                            .buttonStyle(.plain)
                            .help("Читать «\(book.title)»")
                            .contextMenu {
                                 Button("Открыть") { open(book.id) }
                                 Button("Изменить данные книги…") { editing = book }
                                 membershipMenu(book)
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 25)
                }
            }
            status
        }
        .foregroundStyle(DeckColor.type)
        .background(alignment: .trailing) {
            if let revealedCollection {
                CollectionConstellation(id: revealedCollection)
                    .frame(width: 440, height: 235)
                    .padding(.trailing, 32)
                    .opacity(revealOpacity)
            }
        }
        .onChange(of: selectedCollection?.id) { _, id in
            revealedCollection = reduceMotion ? nil : id
            revealOpacity = 0.38
        }
        .task(id: revealedCollection) {
            guard revealedCollection != nil else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            withAnimation(.easeOut(duration: 0.85)) { revealOpacity = 0 }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { revealedCollection = nil }
        }
        .background {
            ReadingKeys(inFocusMode: false, blocked: editing != nil || editingCollection != nil ||
                            deletingCollection != nil || library.message != nil || lastOpened == nil,
                        onShelf: true) { _ in
                if let lastOpened { open(lastOpened.id) }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlay {
            if targeted {
                Rectangle().strokeBorder(DeckColor.type, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let supported = urls.filter { $0.isFileURL && BookFormat(fileExtension: $0.pathExtension) != nil }
            guard !supported.isEmpty else { return false }
            library.importBooks(supported)
            return true
        } isTargeted: { targeted = $0 }
        .sheet(item: $editing) { book in
            BookDetails(book: book) { title, author, year in
                library.updateDetails(book, title: title, author: author, year: year)
            }
        }
        .sheet(item: $editingCollection) { edit in
            CollectionEditor(library: library, edit: edit) { id in
                if edit.book == nil { collectionID = id.uuidString }
            }
        }
        .confirmationDialog("Удалить коллекцию?", isPresented: Binding(
            get: { deletingCollection != nil },
            set: { if !$0 { deletingCollection = nil } }
        ), titleVisibility: .visible, presenting: deletingCollection) { collection in
            Button("Удалить коллекцию", role: .destructive) { library.deleteCollection(collection.id) }
            Button("Отмена", role: .cancel) {}
        } message: { collection in
            Text("Коллекция «\(collection.name)» исчезнет. Книги останутся на полке.")
        }
    }

    private var readingShelf: some View {
        HStack(spacing: 10) {
            if let last = lastOpened {
                Button("Продолжить чтение") { open(last.id) }
                    .buttonStyle(DeckButton())
                    .help("Продолжить «\(last.title)» (⌘⇧R)")
                Text(last.title).lineLimit(1).foregroundStyle(DeckColor.muted)
            }
            Spacer(minLength: 10)
            collectionMenu
            if !library.books.isEmpty {
                Button("В процессе") { inProgressOnly.toggle() }
                    .buttonStyle(DeckButton(strong: inProgressOnly))
                    .accessibilityAddTraits(inProgressOnly ? .isSelected : [])
                    .help(inProgressOnly ? "Показать все книги" : "Показать начатые книги")
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.horizontal, 32)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(DeckColor.rule).frame(height: 1) }
    }

    private var collectionMenu: some View {
        let selected = selectedCollection
        return Menu {
            Picker("Показать", selection: Binding(
                get: { selectedCollection?.id.uuidString ?? "" }, set: { collectionID = $0 }
            )) {
                Text("Все книги").tag("")
                ForEach(library.collections) { Text($0.name).tag($0.id.uuidString) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Новая коллекция…") { editingCollection = CollectionEdit() }
            if let selected {
                Button("Переименовать…") { editingCollection = CollectionEdit(collection: selected) }
                Button("Удалить коллекцию…", role: .destructive) { deletingCollection = selected }
            }
        } label: {
            HStack(spacing: 5) {
                if let selected {
                    CollectionConstellation(id: selected.id, miniature: true)
                        .frame(width: 28, height: 15)
                }
                Text(selected.map { "[ Коллекции: \($0.name) ]" } ?? "[ Коллекции ]")
                    .lineLimit(1)
                    .frame(maxWidth: 200)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Коллекции")
        .help(selected?.name ?? "Подборки на полке")
    }

    private func membershipMenu(_ book: Book) -> some View {
        Menu("Коллекции") {
            ForEach(library.collections) { collection in
                Toggle(collection.name, isOn: Binding(
                    get: { library.collections.first(where: { $0.id == collection.id })?.books.contains(book.id) == true },
                    set: { isMember in library.setBook(book.id, inCollection: collection.id, isMember: isMember) }
                ))
            }
            if !library.collections.isEmpty { Divider() }
            Button("Добавить в новую коллекцию…") { editingCollection = CollectionEdit(book: book.id) }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 15) {
            VStack(alignment: .leading, spacing: 4) {
                Text("[INKDECK]")
                    .font(.system(size: 31, weight: .heavy, design: .monospaced))
                    .tracking(-1.8)
                    .foregroundStyle(DeckColor.type)
                    .accessibilityAddTraits(.isHeader)
                Text("Книжная полка")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
            }
            Spacer()
            HStack(spacing: 6) {
                Button { searchFocused = true } label: {
                    Text("/").font(.system(.body, design: .monospaced).bold())
                        .foregroundStyle(DeckColor.muted)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f")
                .accessibilityLabel("Поиск по полке")
                TextField("Название, автор, год", text: $search)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !search.isEmpty {
                    Button { search = "" } label: { Text("x").font(.system(.body, design: .monospaced)) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Очистить поиск")
                }
            }
            .padding(8)
            .frame(width: 206)
            .background(DeckColor.panel)
            .overlay(Rectangle().strokeBorder(searchFocused ? DeckColor.type : DeckColor.rule))
            Button { library.pickBooks() } label: {
                Text("+ Добавить книги")
            }
            .buttonStyle(DeckButton(strong: true))
            .disabled(library.isImporting)
            .help("Добавить книги (⌘O)")
            sourceMenu
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 21)
    }

    private var sourceMenu: some View {
        Menu {
            Button(library.sourcePath == nil ? "Выбрать папку…" : "Сменить папку…") { library.pickSource() }
            if library.sourcePath != nil {
                Button("Проверить папку (⌘R)") { library.refreshSource() }
                Button("Отключить папку") { library.setSource(nil) }
            }
        } label: {
            Text("[ Источник ]").font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(library.sourcePath ?? "Выбрать папку с книгами")
        .accessibilityLabel("Источник книг")
    }

    private var emptyShelf: some View {
        VStack(spacing: 14) {
            Text("""
               .--. .----.
               |##| |: : | /#
               |##| |: : |/#/
            ==='--'='----'===
            """)
            .font(.system(size: 20, weight: .medium, design: .monospaced))
            .foregroundStyle(DeckColor.type)
            .accessibilityHidden(true)
            Text("Первая книга на полку")
                .font(.system(size: 21, weight: .semibold, design: .monospaced))
            Text("Перетащи сюда PDF, EPUB, DOCX или FB2\nили выбери файлы через ⌘O.")
                .foregroundStyle(DeckColor.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var status: some View {
        HStack(spacing: 10) {
            if library.isImporting {
                ProgressView().controlSize(.small)
                Text("Добавляю книги…")
            } else {
                Text(">     На полке: \(library.books.count)")
                if matches.count != library.books.count { Text("Найдено: \(matches.count)") }
            }
            Spacer()
            if let path = library.sourcePath {
                Text("Папка: \(URL(fileURLWithPath: path).lastPathComponent)")
                    .lineLimit(1)
                    .help(path)
            }
            Text("PDF / EPUB / DOCX / FB2")
            if let showSearch {
                Button("[ Поиск ⌘K ]", action: showSearch)
                    .buttonStyle(.plain)
                    .foregroundStyle(DeckColor.type)
                    .help("Поиск по книгам, заметкам и цитатам")
            }
            SettingsLink { Text("[ Настройки ]").foregroundStyle(DeckColor.type) }
                .buttonStyle(.plain)
                .help("Настройки Inkdeck (⌘,)")
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(DeckColor.muted)
        .padding(.horizontal, 32)
        .frame(height: 31)
        .background(DeckColor.panel)
        .overlay(alignment: .top) { Rectangle().fill(DeckColor.rule).frame(height: 1) }
    }
}

private struct BookTile: View {
    let book: Book
    let directory: URL
    let position: ReadingPosition?
    @State private var cover: CGImage?
    @State private var hovering = false
    @State private var readingLength: ReadingLength?

    private var progress: Double {
        guard let position, book.units > 0 else { return 0 }
        if book.format == .pdf {
            let page = min(max(position.unit, 0), book.units - 1) + 1
            return Double(page) / Double(book.units)
        }
        return readingLength?.fraction(at: position) ?? position.fraction(in: book.units)
    }

    private var pageCount: String {
        if book.format == .pdf { return "\(book.units) стр." }
        if let readingLength { return "≈\(readingLength.estimatedPages) стр." }
        return "— стр."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .aspectRatio(0.73, contentMode: .fit)
                    .overlay {
                        if let cover {
                            Image(decorative: cover, scale: 1).resizable().scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .saturation(0)
                                .background(DeckColor.panel)
                        } else {
                            fallback
                        }
                    }
                Text("[\(book.format.rawValue)]")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .foregroundStyle(DeckColor.ink)
                    .background(DeckColor.type)
                    .padding(8)
            }
            .overlay(Rectangle().strokeBorder(hovering ? DeckColor.type : DeckColor.rule))
            .accessibilityHidden(true)
            Text(book.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .foregroundStyle(DeckColor.type)
            Text(book.author.isEmpty ? "Автор не указан" : book.author)
                .font(.system(size: 12))
                .foregroundStyle(DeckColor.muted)
                .lineLimit(1)
            readingStatus
            let noteCount = book.notes.filter { !$0.isHighlightOnly }.count
            let markCount = book.notes.filter(\.isHighlightOnly).count
            Text("\(book.year.isEmpty ? "-" : book.year) / Заметок: \(noteCount)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DeckColor.muted)
                .lineLimit(1)
            if markCount > 0 {
                Text("Выделений: \(markCount)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
            }
        }
        .padding(.bottom, 2)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task(id: book.coverPath) {
            if let path = book.coverPath {
                let url = directory.appendingPathComponent(path)
                let image = await ShelfCoverLoader.shared.load(url)
                if !Task.isCancelled { cover = image }
            }
        }
        .task(id: directory) {
            let length = await ReadingLengthLoader.shared.load(book, in: directory)
            if !Task.isCancelled { readingLength = length }
        }
        .onDisappear { cover = nil }
    }

    private var readingStatus: some View {
        let percent = Int((progress * 100).rounded(.down))
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                Rectangle().fill(DeckColor.rule)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(DeckColor.muted).frame(width: geometry.size.width * progress)
                    }
            }
            .frame(height: 2)
            .accessibilityHidden(true)
            HStack {
                Text(pageCount)
                Spacer(minLength: 4)
                Text("\(percent)%")
                    .foregroundStyle(DeckColor.type)
                    .accessibilityLabel("Прогресс чтения: \(percent)%")
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(DeckColor.muted)
            .lineLimit(1)
        }
        .help(book.format == .pdf ? "Количество страниц PDF" : "Примерное число страниц по объёму текста")
    }

    private var fallback: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: Bookplate.stamp(for: book))
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(DeckColor.type)
                .fixedSize()
            Text(book.title)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .lineLimit(3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(DeckColor.panel)
    }
}

private struct CollectionEdit: Identifiable {
    let id = UUID()
    var collection: BookCollection?
    var book: UUID?
}

private struct CollectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @ObservedObject var library: LibraryStore
    let edit: CollectionEdit
    var saved: (UUID) -> Void
    @State private var name: String

    init(library: LibraryStore, edit: CollectionEdit, saved: @escaping (UUID) -> Void) {
        self.library = library
        self.edit = edit
        self.saved = saved
        _name = State(initialValue: edit.collection?.name ?? "")
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool { library.collectionNameExists(trimmedName, excluding: edit.collection?.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(edit.collection == nil ? "Новая коллекция" : "Переименовать коллекцию").font(.headline)
            TextField("Название коллекции", text: $name)
                .focused($focused)
                .onSubmit(save)
            if duplicate {
                Text("Коллекция с таким названием уже есть.").foregroundStyle(DeckColor.muted)
            }
            HStack {
                Spacer()
                Button("Отмена", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(edit.collection == nil ? "Создать" : "Сохранить", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmedName.isEmpty || duplicate)
            }
        }
        .padding(22)
        .frame(width: 350)
        .onAppear { focused = true }
    }

    private func save() {
        guard !trimmedName.isEmpty, !duplicate else { return }
        let id = library.saveCollection(name: trimmedName, updating: edit.collection?.id, adding: edit.book)
        dismiss()
        if let id { saved(id) }
    }
}

private struct BookDetails: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var author: String
    @State private var year: String
    var save: (String, String, String) -> Void

    init(book: Book, save: @escaping (String, String, String) -> Void) {
        _title = State(initialValue: book.title)
        _author = State(initialValue: book.author)
        _year = State(initialValue: book.year)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Данные книги").font(.headline)
            TextField("Название", text: $title)
            TextField("Автор", text: $author)
            TextField("Год выпуска", text: $year)
            HStack {
                Spacer()
                Button("Отмена", role: .cancel) { dismiss() }
                Button("Сохранить") {
                    save(trim(title), trim(author), trim(year))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(trim(title).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
