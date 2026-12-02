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
    var showShortcuts: (() -> Void)? = nil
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
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return L10n.text("На полке нет книг по этому запросу.") }
        if let collection = selectedCollection, collection.books.isEmpty {
            return L10n.text("В коллекции пока нет книг. Выбери «Все книги», затем добавь книгу через правый клик.")
        }
        return inProgressOnly ? L10n.text("Нет книг в процессе чтения.") : L10n.text("В коллекции пока нет книг.")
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
                            .help(L10n.text("Читать «%@»", String(describing: book.title)))
                            .contextMenu {
                                 Button(L10n.text("Открыть")) { open(book.id) }
                                 Button(L10n.text("Изменить данные книги…")) { editing = book }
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
            ReadingKeys(scope: .shelf, blocked: editing != nil || editingCollection != nil ||
                            deletingCollection != nil || library.message != nil) { action in
                if action == .focusShelf { searchFocused = true }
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
        .confirmationDialog(L10n.text("Удалить коллекцию?"), isPresented: Binding(
            get: { deletingCollection != nil },
            set: { if !$0 { deletingCollection = nil } }
        ), titleVisibility: .visible, presenting: deletingCollection) { collection in
            Button(L10n.text("Удалить коллекцию"), role: .destructive) { library.deleteCollection(collection.id) }
            Button(L10n.text("Отмена"), role: .cancel) {}
        } message: { collection in
            Text(L10n.text("Коллекция «%@» исчезнет. Книги останутся на полке.", String(describing: collection.name)))
        }
    }

    private var readingShelf: some View {
        HStack(spacing: 10) {
            if let last = lastOpened {
                Button(L10n.text("Продолжить чтение")) { open(last.id) }
                    .buttonStyle(DeckButton())
                    .help(L10n.text("Продолжить «%@» (⌘⇧R)", String(describing: last.title)))
                Text(last.title).lineLimit(1).foregroundStyle(DeckColor.muted)
            }
            Spacer(minLength: 10)
            collectionMenu
            if !library.books.isEmpty {
                Button(L10n.text("В процессе")) { inProgressOnly.toggle() }
                    .buttonStyle(DeckButton(strong: inProgressOnly))
                    .accessibilityAddTraits(inProgressOnly ? .isSelected : [])
                    .help(inProgressOnly ? L10n.text("Показать все книги") : L10n.text("Показать начатые книги"))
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
            Picker(L10n.text("Показать"), selection: Binding(
                get: { selectedCollection?.id.uuidString ?? "" }, set: { collectionID = $0 }
            )) {
                Text(L10n.text("Все книги")).tag("")
                ForEach(library.collections) { Text($0.name).tag($0.id.uuidString) }
            }
            .pickerStyle(.inline)
            Divider()
            Button(L10n.text("Новая коллекция…")) { editingCollection = CollectionEdit() }
            if let selected {
                Button(L10n.text("Переименовать…")) { editingCollection = CollectionEdit(collection: selected) }
                Button(L10n.text("Удалить коллекцию…"), role: .destructive) { deletingCollection = selected }
            }
        } label: {
            HStack(spacing: 5) {
                if let selected {
                    CollectionConstellation(id: selected.id, miniature: true)
                        .frame(width: 28, height: 15)
                }
                Text(selected.map { L10n.text("[ Коллекции: %@ ]", String(describing: $0.name)) } ?? L10n.text("[ Коллекции ]"))
                    .lineLimit(1)
                    .frame(maxWidth: 200)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(L10n.text("Коллекции"))
        .help(selected?.name ?? L10n.text("Подборки на полке"))
    }

    private func membershipMenu(_ book: Book) -> some View {
        Menu(L10n.text("Коллекции")) {
            ForEach(library.collections) { collection in
                Toggle(collection.name, isOn: Binding(
                    get: { library.collections.first(where: { $0.id == collection.id })?.books.contains(book.id) == true },
                    set: { isMember in library.setBook(book.id, inCollection: collection.id, isMember: isMember) }
                ))
            }
            if !library.collections.isEmpty { Divider() }
            Button(L10n.text("Добавить в новую коллекцию…")) { editingCollection = CollectionEdit(book: book.id) }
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
                Text(L10n.text("Книжная полка"))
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
                .accessibilityLabel(L10n.text("Поиск по полке"))
                TextField(L10n.text("Название, автор, год"), text: $search)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !search.isEmpty {
                    Button { search = "" } label: { Text("x").font(.system(.body, design: .monospaced)) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.text("Очистить поиск"))
                }
            }
            .padding(8)
            .frame(width: 206)
            .background(DeckColor.panel)
            .overlay(Rectangle().strokeBorder(searchFocused ? DeckColor.type : DeckColor.rule))
            Button { library.pickBooks() } label: {
                Text(L10n.text("+ Добавить книги"))
            }
            .buttonStyle(DeckButton(strong: true))
            .disabled(library.isImporting)
            .help(L10n.text("Добавить книги (⌘O)"))
            sourceMenu
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 21)
    }

    private var sourceMenu: some View {
        Menu {
            Button(library.sourcePath == nil ? L10n.text("Выбрать папку…") : L10n.text("Сменить папку…")) { library.pickSource() }
            if library.sourcePath != nil {
                Button(L10n.text("Проверить папку (⌘R)")) { library.refreshSource() }
                Button(L10n.text("Отключить папку")) { library.setSource(nil) }
            }
        } label: {
            Text(L10n.text("[ Источник ]")).font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(library.sourcePath ?? L10n.text("Выбрать папку с книгами"))
        .accessibilityLabel(L10n.text("Источник книг"))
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
            Text(L10n.text("Первая книга на полку"))
                .font(.system(size: 21, weight: .semibold, design: .monospaced))
            Text(L10n.text("Перетащи сюда PDF, EPUB, DOCX или FB2\nили выбери файлы через ⌘O."))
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
                Text(L10n.text("Добавляю книги…"))
            } else {
                Text(L10n.text(">     На полке: %@", String(describing: library.books.count)))
                if matches.count != library.books.count { Text(L10n.text("Найдено: %@", String(describing: matches.count))) }
            }
            Spacer()
            if let path = library.sourcePath {
                Text(L10n.text("Папка: %@", String(describing: URL(fileURLWithPath: path).lastPathComponent)))
                    .lineLimit(1)
                    .help(path)
            }
            Text("PDF / EPUB / DOCX / FB2")
            if let showSearch {
                Button(L10n.text("[ Поиск ⌘K ]"), action: showSearch)
                    .buttonStyle(.plain)
                    .foregroundStyle(DeckColor.type)
                    .help(L10n.text("Поиск по книгам, заметкам и цитатам"))
            }
            if let showShortcuts {
                Button(action: showShortcuts) { Text("[ ⌨ ]") }
                    .buttonStyle(.plain)
                    .foregroundStyle(DeckColor.type)
                    .help(L10n.text("Горячие клавиши"))
                    .accessibilityLabel(L10n.text("Горячие клавиши"))
            }
            SettingsLink { Text(L10n.text("[ Настройки ]")).foregroundStyle(DeckColor.type) }
                .buttonStyle(.plain)
                .help(L10n.text("Настройки Inkdeck (⌘,)"))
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
        if book.format == .pdf { return L10n.text("%@ стр.", String(describing: book.units)) }
        if let readingLength { return L10n.text("≈%@ стр.", String(describing: readingLength.estimatedPages)) }
        return L10n.text("— стр.")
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
            Text(book.author.isEmpty ? L10n.text("Автор не указан") : book.author)
                .font(.system(size: 12))
                .foregroundStyle(DeckColor.muted)
                .lineLimit(1)
            readingStatus
            let noteCount = book.notes.filter { !$0.isHighlightOnly }.count
            let markCount = book.notes.filter(\.isHighlightOnly).count
            Text(L10n.text("%@ / Заметок: %@", String(describing: book.year.isEmpty ? "-" : book.year), String(describing: noteCount)))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DeckColor.muted)
                .lineLimit(1)
            if markCount > 0 {
                Text(L10n.text("Выделений: %@", String(describing: markCount)))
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
                    .accessibilityLabel(L10n.text("Прогресс чтения: %@%", String(describing: percent)))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(DeckColor.muted)
            .lineLimit(1)
        }
        .help(book.format == .pdf ? L10n.text("Количество страниц PDF") : L10n.text("Примерное число страниц по объёму текста"))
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
            Text(edit.collection == nil ? L10n.text("Новая коллекция") : L10n.text("Переименовать коллекцию")).font(.headline)
            TextField(L10n.text("Название коллекции"), text: $name)
                .focused($focused)
                .onSubmit(save)
            if duplicate {
                Text(L10n.text("Коллекция с таким названием уже есть.")).foregroundStyle(DeckColor.muted)
            }
            HStack {
                Spacer()
                Button(L10n.text("Отмена"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(edit.collection == nil ? L10n.text("Создать") : L10n.text("Сохранить"), action: save)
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
            Text(L10n.text("Данные книги")).font(.headline)
            TextField(L10n.text("Название"), text: $title)
            TextField(L10n.text("Автор"), text: $author)
            TextField(L10n.text("Год выпуска"), text: $year)
            HStack {
                Spacer()
                Button(L10n.text("Отмена"), role: .cancel) { dismiss() }
                Button(L10n.text("Сохранить")) {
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
