import SwiftUI

struct ReaderView: View {
    @ObservedObject var library: LibraryStore
    var book: Book
    var showsAmbient = false
    @Binding var readingFocus: Bool
    var requestedNote: NoteDestination?
    var searchIsOpen = false
    var showShortcuts: (() -> Void)? = nil
    var back: () -> Void
    @AppStorage(PaperTheme.storageKey) private var paperTheme: PaperTheme = .light
    @State private var handle = SurfaceHandle()
    @State private var htmlSurfaceID = UUID()
    @State private var chapterFailed = false
    @State private var jump: ReaderJump?
    @State private var showingNotes = true
    @State private var focusedNote: UUID?
    @State private var draft: ReaderNote?
    @State private var highlightDraft: ReaderNote?
    @State private var toDelete: ReaderNote?
    @State private var showingLocationPicker = false
    @State private var showingBookSearch = false
    @State private var showingTextLayout = false
    @State private var showingDesk = false
    @State private var returnLocations: [ReadingPosition] = []
    @State private var locationRequest: UUID?
    @State private var locationInput = ""
    @FocusState private var locationFieldFocused: Bool
    @State private var readingPosition: ReadingPosition?
    @State private var orderedNotes: [ReaderNote] = []
    @State private var highlights: [TextHighlight] = []

    private var position: ReadingPosition { readingPosition ?? library.position(for: book) }
    private var locationNumber: Int? {
        guard let number = Int(locationInput.trimmingCharacters(in: .whitespaces)),
              number > 0, number <= book.units else { return nil }
        return number
    }

    var body: some View {
        VStack(spacing: 0) {
            if !readingFocus {
                toolbar
                Rectangle().fill(DeckColor.rule).frame(height: 1)
            }
            HStack(spacing: 0) {
                surface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !readingFocus {
                    BookmarkRail(book: book, bookmarks: book.bookmarks ?? [], toggle: toggleBookmark) { mark in
                        jumpFromReading(to: mark.position)
                    } remove: { mark in
                        library.deleteBookmark(mark, from: book.id)
                    }
                }
                if !readingFocus, !orderedNotes.isEmpty {
                    NoteMap(book: book, notes: orderedNotes, position: position, selected: focusedNote, open: open)
                }
                if !readingFocus, showingNotes {
                    Rectangle().fill(DeckColor.rule).frame(width: 1)
                    notes
                        .frame(width: 300)
                }
            }
            .padding(.horizontal, showsAmbient && !readingFocus ? 15 : 0)
            .padding(.bottom, showsAmbient && !readingFocus ? 8 : 0)
            if !readingFocus { navigation }
        }
        .foregroundStyle(DeckColor.type)
        .onAppear {
            if book.format == .pdf, library.savedPosition(for: book) == nil {
                library.record(position, for: book.id)
            }
        }
        .background {
            ReadingKeys(scope: .reader, inFocusMode: readingFocus,
                        blocked: searchIsOpen || draft != nil || highlightDraft != nil ||
                            showingLocationPicker || showingBookSearch || showingTextLayout || showingDesk ||
                            toDelete != nil || library.message != nil,
                        perform: perform)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .onChange(of: book.notes, initial: true) { _, notes in
            orderedNotes = notes.inReadingOrder
            highlights = notes.compactMap(\.textHighlight)
        }
        .onChange(of: requestedNote, initial: true) { _, destination in
            if let destination, let note = book.notes.first(where: { $0.id == destination.note }) {
                open(note)
            }
        }
        .sheet(item: $draft) { note in
            NoteEditor(note: note, location: book.label(for: note.position)) { revised in
                library.save(revised, for: book.id)
                if revised.highlight != nil { handle.clearSelection?() }
                showingNotes = true
                focusedNote = revised.id
            }
        }
        .sheet(isPresented: $showingLocationPicker) { locationSheet }
        .sheet(isPresented: $showingBookSearch) {
            BookSearchView(book: book, directory: library.directory(for: book)) { hit in
                showingBookSearch = false
                jumpFromReading(to: hit.position, emphasize: true, match: hit.text)
            }
        }
        .sheet(isPresented: $showingDesk) {
            ReaderDesk(book: book, notes: orderedNotes) { note in
                showingDesk = false
                open(note)
            }
        }
        .confirmationDialog(toDelete?.isHighlightOnly == true ? L10n.text("Удалить выделение?") : L10n.text("Удалить заметку?"), isPresented: Binding(
            get: { toDelete != nil },
            set: { if !$0 { toDelete = nil } }
        ), titleVisibility: .visible) {
            Button(L10n.text("Удалить"), role: .destructive) {
                if let toDelete {
                    library.deleteNote(toDelete, from: book.id)
                    if focusedNote == toDelete.id { focusedNote = nil }
                }
            }
            Button(L10n.text("Отмена"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private var surface: some View {
        let directory = library.directory(for: book)
        if book.format == .pdf {
            PDFSurface(url: directory.appendingPathComponent(book.originalPath),
                       start: position, jump: jump, highlights: highlights, paperTheme: paperTheme,
                       handle: handle, onPosition: record)
        } else {
            let surfaceID = htmlSurfaceID
            ZStack {
                HTMLSurface(root: directory.appendingPathComponent("pages", isDirectory: true),
                            chapters: book.chapters, start: position, jump: jump,
                            highlights: highlights, textLayout: book.textLayout ?? .standard, paperTheme: paperTheme,
                            handle: handle, onPosition: record, onLoadFailure: {
                                if htmlSurfaceID == surfaceID { chapterFailed = true }
                            }) { unit, fragment in
                    jumpFromReading(to: ReadingPosition(unit: unit), fragment: fragment)
                }
                .id(surfaceID)
                .allowsHitTesting(!chapterFailed)
                .accessibilityHidden(chapterFailed)

                if chapterFailed {
                    VStack(spacing: 12) {
                        Text(L10n.text("Не удалось открыть главу"))
                            .font(.headline)
                        HStack(spacing: 10) {
                            Button(L10n.text("Открыть снова"), action: retryChapter)
                                .buttonStyle(DeckButton(strong: true))
                            Button(L10n.text("К полке"), action: backToShelf)
                                .buttonStyle(DeckButton())
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DeckColor.panel)
                }
            }
        }
    }

    private func retryChapter() {
        // After a process crash, reopen at the latest saved scroll position.
        // A pending jump may also contain a chapter fragment or search match.
        if jump?.position != position { jump = nil }
        locationRequest = nil
        handle = SurfaceHandle()
        chapterFailed = false
        htmlSurfaceID = UUID()
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button(action: backToShelf) { Text(L10n.text("< Полка")) }
                .buttonStyle(DeckButton())
                .keyboardShortcut("[", modifiers: .command)
                .help(L10n.text("Назад к полке (⌘[)"))
                .fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(book.author.isEmpty ? book.format.rawValue : book.author)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            Button("◐") { paperTheme = paperTheme == .night ? .light : .night }
                .buttonStyle(DeckButton(strong: paperTheme == .night))
                .help(paperTheme == .night ? L10n.text("Включить светлую бумагу") : L10n.text("Включить ночную бумагу"))
                .accessibilityLabel(L10n.text("Ночная бумага"))
                .accessibilityAddTraits(paperTheme == .night ? .isSelected : [])
                .fixedSize()
            if book.format != .pdf {
                Button("Aa") { showingTextLayout = true }
                    .buttonStyle(DeckButton())
                    .help(L10n.text("Настройки текста этой книги"))
                    .accessibilityLabel(L10n.text("Настройки текста"))
                    .fixedSize()
                    .popover(isPresented: $showingTextLayout) {
                        TextLayoutEditor(layout: book.textLayout ?? .standard) { layout in
                            library.saveTextLayout(layout, for: book)
                            showingTextLayout = false
                        }
                    }
            }
            Button(L10n.text("Фокус")) { readingFocus.toggle() }
                .buttonStyle(DeckButton())
                .help(L10n.text("Только текст (F); выйти — Esc"))
                .fixedSize()
            Button(L10n.text("Стол")) { showingDesk = true }
                .buttonStyle(DeckButton())
                .help(L10n.text("Стол читателя (⌘⇧D)"))
                .accessibilityLabel(L10n.text("Стол читателя"))
                .fixedSize()
            if let showShortcuts {
                Button("⌨", action: showShortcuts)
                    .buttonStyle(DeckButton())
                    .help(L10n.text("Горячие клавиши"))
                    .accessibilityLabel(L10n.text("Горячие клавиши"))
                    .fixedSize()
            }
            Button { showingNotes.toggle() } label: {
                Text(L10n.text("Поля: %@", String(describing: book.notes.count)))
            }
            .buttonStyle(DeckButton())
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .help(L10n.text("Показать / скрыть заметки (⌘⇧N)"))
            .fixedSize()
            Button(action: pickHighlight) { Text(L10n.text("Выделить")) }
                .buttonStyle(DeckButton())
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .help(L10n.text("Выделить выбранный текст цветом (⇧⌘H)"))
                .fixedSize()
                .popover(item: $highlightDraft) { note in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("Цвет выделения"))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        HighlightPalette(selection: note.highlight, canClear: false) { color in
                            var updated = note
                            updated.highlight = color
                            library.save(updated, for: book.id)
                            highlightDraft = nil
                            handle.clearSelection?()
                            focusedNote = updated.id
                        }
                    }
                    .padding(12)
                }
            Button(action: addNote) { Text(L10n.text("+ Заметка")) }
                .buttonStyle(DeckButton(strong: true))
                .keyboardShortcut("n")
                .help(L10n.text("Новая заметка или цитата из выделения (⌘N)"))
                .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.text("Поля книги"))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(DeckColor.type)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button(L10n.text("Импортировать заметки…")) {
                        captured { library.importNotes(into: book, at: $0.position) }
                    }
                    Divider()
                    Button(L10n.text("Экспортировать Markdown…")) { library.exportNotes(from: book, markdown: true) }
                        .disabled(book.notes.isEmpty)
                    Button(L10n.text("Экспортировать архив Inkdeck…")) { library.exportNotes(from: book, markdown: false) }
                        .disabled(book.notes.isEmpty)
                } label: {
                    Text("...").font(.system(.body, design: .monospaced))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 30)
                .help(L10n.text("Импорт и экспорт заметок"))
                .accessibilityLabel(L10n.text("Импорт и экспорт заметок"))
            }
            .padding(13)
            Rectangle().fill(DeckColor.rule).frame(height: 1)
            if orderedNotes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("[...]")
                        .foregroundStyle(DeckColor.muted)
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .accessibilityHidden(true)
                    Text(L10n.text("⌘N — заметка. ⇧⌘H — цвет для выделенного текста."))
                        .foregroundStyle(DeckColor.muted)
                        .font(.system(size: 13))
                        .lineSpacing(4)
                    Button(L10n.text("Импортировать заметки…")) {
                        captured { library.importNotes(into: book, at: $0.position) }
                    }
                    .buttonStyle(DeckButton())
                }
                .padding(15)
                Spacer()
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(orderedNotes) { note in
                                noteRow(note)
                                    .id(note.id)
                            }
                        }
                        .padding(11)
                    }
                    .onChange(of: focusedNote) { _, id in
                        if let id { scroll.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DeckColor.panel.opacity(showsAmbient ? 0.50 : 1))
    }

    private func noteRow(_ note: ReaderNote) -> some View {
        let current = note.id == focusedNote
        return Button { open(note) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if let highlight = note.highlight {
                        Rectangle().fill(highlight.swatch).frame(width: 8, height: 8)
                            .accessibilityLabel(highlight.name)
                    }
                    Text(book.label(for: note.position))
                        .foregroundStyle(DeckColor.muted)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                }
                if !note.quote.isEmpty {
                    Text("«\(note.quote)»")
                        .foregroundStyle(DeckColor.type)
                        .font(.system(size: 12, design: .serif))
                        .lineLimit(3)
                }
                if !note.text.isEmpty {
                    Text(note.text)
                        .foregroundStyle(DeckColor.type)
                        .font(.system(size: 12))
                        .lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(DeckColor.ink)
            .overlay(alignment: .leading) {
                Rectangle().fill(current ? DeckColor.type : DeckColor.rule).frame(width: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(note.isHighlightOnly ? L10n.text("Изменить выделение…") : L10n.text("Изменить заметку…")) { draft = note }
            Button(note.isHighlightOnly ? L10n.text("Удалить выделение…") : L10n.text("Удалить заметку…"), role: .destructive) { toDelete = note }
        }
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button { step(-1) } label: { Text("<") }
                .buttonStyle(DeckButton())
                .disabled(position.unit <= 0)
                .help(L10n.text("Предыдущая страница или раздел (←)"))
                .accessibilityLabel(L10n.text("Предыдущая страница или раздел"))
            locationPicker
            Button { step(1) } label: { Text(">") }
                .buttonStyle(DeckButton())
                .disabled(position.unit + 1 >= book.units)
                .help(L10n.text("Следующая страница или раздел (→)"))
                .accessibilityLabel(L10n.text("Следующая страница или раздел"))
            if book.format != .pdf {
                Text("\(Int(position.unitProgress * 100))%")
                    .foregroundStyle(DeckColor.muted)
            }
            Spacer()
            Button(L10n.text("Найти"), action: showBookSearch)
                .buttonStyle(DeckButton())
                .help(L10n.text("Поиск по тексту книги (⌘F)"))
            Button(L10n.text("Назад к чтению"), action: returnToReading)
                .buttonStyle(DeckButton())
                .disabled(returnLocations.isEmpty)
                .help(L10n.text("Вернуться к месту перед переходом (⌥⌘←)"))
            Button { shiftNote(-1) } label: {
                Text(L10n.text("^ Пред."))
            }
            .buttonStyle(DeckButton())
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(orderedNotes.isEmpty)
            .help(L10n.text("Предыдущая заметка (⌥⌘↑)"))
            Button { shiftNote(1) } label: {
                Text(L10n.text("v След."))
            }
            .buttonStyle(DeckButton())
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(orderedNotes.isEmpty)
            .help(L10n.text("Следующая заметка (⌥⌘↓)"))
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(.horizontal, 15)
        .padding(.vertical, 7)
        .background(DeckColor.ink)
        .overlay(alignment: .top) { Rectangle().fill(DeckColor.rule).frame(height: 1) }
    }

    @ViewBuilder
    private var locationPicker: some View {
        if book.format == .pdf {
            Button(action: showLocationPicker) {
                Text("\(position.unit + 1) / \(book.units)")
            }
            .buttonStyle(DeckButton())
            .help(L10n.text("Перейти на страницу (⌘G)"))
        } else if book.units > 1 {
            Menu {
                Button(L10n.text("Перейти по номеру…"), action: showLocationPicker)
                Divider()
                ForEach(Array(book.chapters.enumerated()), id: \.offset) { index, chapter in
                    Button(chapter.title) { jumpFromReading(to: ReadingPosition(unit: index)) }
                }
            } label: {
                Text(book.label(for: position)).lineLimit(1)
            }
            .frame(maxWidth: 180)
        } else {
            Text(book.format.rawValue).foregroundStyle(DeckColor.muted)
        }
    }

    private var locationSheet: some View {
        let label = book.format == .pdf ? L10n.text("Номер страницы") : L10n.text("Номер раздела")
        return VStack(alignment: .leading, spacing: 12) {
            Text(label).font(.headline)
            TextField("1–\(book.units)", text: $locationInput)
                .accessibilityLabel(label)
                .focused($locationFieldFocused)
                .onSubmit(goToLocation)
            Text(L10n.text("От 1 до %@", String(describing: book.units))).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L10n.text("Отмена"), role: .cancel) { showingLocationPicker = false }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.text("Перейти"), action: goToLocation)
                    .disabled(locationNumber == nil)
            }
        }
        .padding(20)
        .frame(width: 280)
        .onAppear { locationFieldFocused = true }
    }

    private func showLocationPicker() {
        locationInput = ""
        showingLocationPicker = true
    }

    private func goToLocation() {
        guard let number = locationNumber else { return }
        showingLocationPicker = false
        jumpFromReading(to: ReadingPosition(unit: number - 1))
    }

    private func perform(_ action: ReadingKeys.Action) {
        switch action {
        case .toggleFocus: readingFocus.toggle()
        case .leaveFocus: readingFocus = false
        case .step(let direction): step(direction)
        case .scroll(let direction): scrollScreen(direction)
        case .first: jumpFromReading(to: ReadingPosition())
        case .last: jumpFromReading(to: ReadingPosition(unit: book.units - 1, progress: book.format == .pdf ? 0 : 1))
        case .goToLocation: showLocationPicker()
        case .find: showBookSearch()
        case .returnToReading: returnToReading()
        case .desk: showingDesk = true
        case .bookmark: toggleBookmark()
        case .backToShelf: backToShelf()
        case .note: addNote()
        case .highlight: pickHighlight()
        case .toggleNotes: showingNotes.toggle()
        case .shiftNote(let direction): shiftNote(direction)
        default: break
        }
    }

    private func toggleBookmark() {
        if let capture = handle.bookmarkCapture {
            capture { library.toggleBookmark($0, for: book.id) }
        } else {
            library.toggleBookmark(Capture(position: position), for: book.id)
        }
    }

    private func showBookSearch() {
        showingBookSearch = true
    }

    private func returnToReading() {
        guard let origin = returnLocations.popLast() else { return }
        focusedNote = nil
        navigate(origin)
    }

    private func backToShelf() {
        captureReadingLocation { origin in
            record(origin)
            back()
        }
    }

    private func scrollScreen(_ direction: Int) {
        guard book.format != .pdf else {
            step(direction)
            return
        }
        let currentUnit = position.unit
        let unit = currentUnit + direction
        let jumpID = jump?.id
        handle.scrollScreen?(direction, currentUnit, jumpID) {
            guard jump?.id == jumpID, (0..<book.units).contains(unit) else { return }
            navigate(ReadingPosition(unit: unit, progress: direction < 0 ? 1 : 0))
        }
    }

    private func step(_ direction: Int) {
        let unit = position.unit + direction
        guard (0..<book.units).contains(unit) else { return }
        navigate(ReadingPosition(unit: unit))
    }

    private func addNote() {
        captured { draft = note(for: $0) }
    }

    private func pickHighlight() {
        captured { capture in
            guard !capture.quote.isEmpty else {
                library.message = L10n.text("Сначала выдели текст в книге, затем выбери цвет.")
                return
            }
            highlightDraft = note(for: capture)
        }
    }

    private func note(for capture: Capture) -> ReaderNote {
        if !capture.quote.isEmpty, let existing = book.notes.first(where: {
            $0.quote == capture.quote && $0.position.matchesSelection(capture.position)
        }) {
            return existing
        }
        return ReaderNote(quote: capture.quote, text: "", position: capture.position)
    }

    private func captured(_ completion: @escaping (Capture) -> Void) {
        if let capture = handle.capture {
            capture(completion)
        } else {
            completion(Capture(position: position))
        }
    }

    private func open(_ note: ReaderNote) {
        focusedNote = note.id
        showingNotes = true
        jumpFromReading(to: note.position, emphasize: note.highlight == nil)
    }

    private func shiftNote(_ direction: Int) {
        let notes = orderedNotes
        guard !notes.isEmpty else { return }
        showingNotes = true
        if let index = notes.firstIndex(where: { $0.id == focusedNote }) {
            open(notes[(index + direction + notes.count) % notes.count])
        } else if direction > 0 {
            open(notes.first(where: {
                ($0.position.unit, $0.position.progress) >= (position.unit, position.progress)
            }) ?? notes[0])
        } else {
            open(notes.last(where: {
                ($0.position.unit, $0.position.progress) <= (position.unit, position.progress)
            }) ?? notes[notes.count - 1])
        }
    }

    private func jumpFromReading(to target: ReadingPosition, fragment: String? = nil,
                                 emphasize: Bool = false, match: String? = nil) {
        captureReadingLocation { origin in
            if (origin != target || fragment != nil), returnLocations.last != origin {
                if returnLocations.count == 32 { returnLocations.removeFirst() }
                returnLocations.append(origin)
            }
            navigate(target, fragment: fragment, emphasize: emphasize, match: match)
        }
    }

    private func captureReadingLocation(_ complete: @escaping (ReadingPosition) -> Void) {
        let request = UUID()
        locationRequest = request
        if let location = handle.readingLocation {
            location { origin in
                guard locationRequest == request else { return }
                locationRequest = nil
                complete(origin)
            }
        } else {
            locationRequest = nil
            complete(position)
        }
    }

    private func navigate(_ position: ReadingPosition, fragment: String? = nil,
                          emphasize: Bool = false, match: String? = nil) {
        guard position.isValid(in: book.units) else { return }
        locationRequest = nil
        jump = ReaderJump(position: position, fragment: fragment, emphasize: emphasize, match: match)
        record(position)
    }

    private func record(_ position: ReadingPosition) {
        guard position.isValid(in: book.units), self.position != position else { return }
        readingPosition = position
        library.record(position, for: book.id)
    }
}

private struct NoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var note: ReaderNote
    var location: String
    var save: (ReaderNote) -> Void

    init(note: ReaderNote, location: String, save: @escaping (ReaderNote) -> Void) {
        _note = State(initialValue: note)
        self.location = location
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("Заметка")).font(.headline)
                Spacer()
                Text(location).foregroundStyle(.secondary).lineLimit(1)
            }
            if !note.quote.isEmpty {
                Text("«\(note.quote)»")
                    .font(.system(size: 15, design: .serif))
                    .foregroundStyle(DeckColor.type)
                    .lineLimit(4)
                HStack(spacing: 9) {
                    Text(L10n.text("Цвет")).font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DeckColor.muted)
                    HighlightPalette(selection: note.highlight, canClear: true) { note.highlight = $0 }
                }
            }
            TextEditor(text: $note.text)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
                .padding(5)
                .background(DeckColor.ink)
                .overlay(Rectangle().strokeBorder(focused ? DeckColor.type : DeckColor.rule))
                .frame(height: 128)
                .focused($focused)
                .accessibilityLabel(L10n.text("Текст заметки"))
            HStack {
                Spacer()
                Button(L10n.text("Отмена"), role: .cancel) { dismiss() }
                Button(L10n.text("Сохранить")) {
                    note.text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(note)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(note.quote.isEmpty && note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { focused = true }
    }
}

private struct HighlightPalette: View {
    let selection: HighlightColor?
    let canClear: Bool
    var choose: (HighlightColor?) -> Void

    var body: some View {
        HStack(spacing: 5) {
            if canClear {
                Button { choose(nil) } label: {
                    Text("-")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .frame(width: 23, height: 23)
                        .overlay(Rectangle().strokeBorder(selection == nil ? DeckColor.type : DeckColor.rule))
                }
                .buttonStyle(.plain)
                .help(L10n.text("Без цвета"))
                .accessibilityLabel(L10n.text("Без цвета"))
                .accessibilityAddTraits(selection == nil ? .isSelected : [])
            }
            ForEach(HighlightColor.allCases) { color in
                Button { choose(color) } label: {
                    Rectangle().fill(color.swatch)
                        .frame(width: 15, height: 15)
                        .padding(4)
                        .overlay(Rectangle().strokeBorder(selection == color ? DeckColor.type : DeckColor.rule))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(color.name)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }
}

extension HighlightColor {
    var swatch: Color {
        Color(red: Double(rgb.0) / 255, green: Double(rgb.1) / 255, blue: Double(rgb.2) / 255)
    }
}
