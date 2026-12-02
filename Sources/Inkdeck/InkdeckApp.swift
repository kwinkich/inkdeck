import AppKit
import SwiftUI

@main
struct InkdeckApp: App {
    @NSApplicationDelegateAdaptor(InkdeckDelegate.self) private var delegate
    @StateObject private var commands = AppCommands()
    @AppStorage(AppLanguage.storageKey) private var language = ""

    var body: some Scene {
        Window("Inkdeck", id: "inkdeck") {
            if AppLanguage(rawValue: language) != nil {
                ContentView(library: delegate.library, commands: commands)
                    .environment(\.locale, Locale(identifier: language))
            } else {
                LanguageChoice { language = $0.rawValue }
            }
        }
        .defaultSize(width: 1080, height: 740)
        .commands {
            if AppLanguage(rawValue: language) != nil {
                InkdeckCommands(library: delegate.library, commands: commands)
            }
        }
        Settings { AppearanceSettings().id(language) }
    }
}

private struct LanguageChoice: View {
    let choose: (AppLanguage) -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("[ INKDECK ]")
                .font(.system(size: 24, weight: .bold, design: .monospaced))
            VStack(spacing: 4) {
                Text("Выбери язык").environment(\.locale, Locale(identifier: "ru"))
                Text("Choose your language").environment(\.locale, Locale(identifier: "en"))
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                Button("Русский") { choose(.russian) }
                    .buttonStyle(DeckButton())
                    .environment(\.locale, Locale(identifier: "ru"))
                Button("English") { choose(.english) }
                    .buttonStyle(DeckButton())
                    .environment(\.locale, Locale(identifier: "en"))
            }
        }
        .padding(32)
        .frame(minWidth: 780, minHeight: 500)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.ink)
        .preferredColorScheme(.dark)
    }
}

@MainActor
final class AppCommands: ObservableObject {
    @Published private(set) var searchToken = 0
    @Published private(set) var focusToken = 0
    @Published private(set) var resumeToken = 0
    @Published private(set) var shortcutsToken = 0

    func search() { searchToken &+= 1 }
    func toggleFocus() { focusToken &+= 1 }
    func resume() { resumeToken &+= 1 }
    func shortcuts() { shortcutsToken &+= 1 }
}

private struct InkdeckCommands: Commands {
    @ObservedObject var library: LibraryStore
    var commands: AppCommands

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L10n.text("Проверить обновления…")) {
                if let url = URL(string: "https://github.com/kwinkich/inkdeck/releases/latest") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button(L10n.text("Сайт и документация")) {
                if let url = URL(string: "https://inkdeck.space/") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button(L10n.text("Сообщить о проблеме…")) {
                if let url = URL(string: "https://github.com/kwinkich/inkdeck/issues") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button(L10n.text("Добавить книги…")) { library.pickBooks() }
                .keyboardShortcut("o")
            Button(L10n.text("Выбрать папку с книгами…")) { library.pickSource() }
            Button(L10n.text("Проверить папку с книгами")) { library.refreshSource() }
                .keyboardShortcut("r")
            Divider()
            Button(L10n.text("Поиск по библиотеке…")) { commands.search() }
                .keyboardShortcut("k")
        }
        CommandMenu(L10n.text("Чтение")) {
            Button(L10n.text("Продолжить чтение")) { commands.resume() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button(L10n.text("Только текст")) { commands.toggleFocus() }
        }
        CommandGroup(replacing: .help) {
            Button(L10n.text("Горячие клавиши")) { commands.shortcuts() }
                .keyboardShortcut("/", modifiers: [.command, .shift])
            Divider()
            Button(L10n.text("Сайт и документация")) {
                if let url = URL(string: "https://inkdeck.space/") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

@MainActor
final class InkdeckDelegate: NSObject, NSApplicationDelegate {
    let library = LibraryStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        library.refreshSource(reportErrors: false)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        library.importBooks(urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        library.flush()
    }
}

private struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BackgroundStyle.storageKey) private var backgroundStyle: BackgroundStyle = .none
    @AppStorage(BackgroundStyle.intensityKey) private var backgroundIntensity = 1.0
    @AppStorage("lastOpenedBook") private var lastOpenedBook = ""
    @ObservedObject var library: LibraryStore
    @ObservedObject var commands: AppCommands
    @State private var openBook: UUID?
    @State private var requestedNote: NoteDestination?
    @State private var readingFocus = false
    @State private var showingSearch = false
    @State private var showingShortcuts = false

    var body: some View {
        Group {
            if let book = library.books.first(where: { $0.id == openBook }) {
                ReaderView(library: library, book: book, showsAmbient: backgroundStyle != .none && backgroundIntensity > 0,
                           readingFocus: $readingFocus, requestedNote: requestedNote, searchIsOpen: showingSearch,
                           showShortcuts: { showingShortcuts = true }) {
                    library.flush()
                    openBook = nil
                    requestedNote = nil
                    readingFocus = false
                }
                .id(book.id)
            } else {
                ShelfView(library: library, showSearch: { showingSearch = true },
                          showShortcuts: { showingShortcuts = true },
                          lastBook: UUID(uuidString: lastOpenedBook), open: openDocument)
            }
        }
        .frame(minWidth: 780, minHeight: 500)
        .background {
            AmbientBackground(style: readingFocus ? .none : backgroundStyle)
            ReadingKeys(scope: .app, blocked: library.message != nil, perform: performApp)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .preferredColorScheme(.dark)
        .tint(DeckColor.type)
        .onChange(of: commands.searchToken) { _, _ in showingSearch = true }
        .onChange(of: commands.resumeToken) { _, _ in
            guard openBook == nil, !showingSearch, library.message == nil,
                  let id = UUID(uuidString: lastOpenedBook),
                  library.books.contains(where: { $0.id == id }) else { return }
            openBook = id
        }
        .onChange(of: commands.focusToken) { _, _ in
            if openBook != nil { readingFocus.toggle() }
        }
        .onChange(of: commands.shortcutsToken) { _, _ in
            showingSearch = false
            showingShortcuts = true
        }
        .sheet(isPresented: $showingShortcuts) {
            ShortcutsView()
        }
        .sheet(isPresented: $showingSearch) {
            QuickSearchView(books: library.books, open: openResult)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { library.flush() }
        }
        .alert("Inkdeck", isPresented: Binding(
            get: { library.message != nil },
            set: { if !$0 { library.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
    }

    private func performApp(_ action: ReadingKeys.Action) {
        switch action {
        case .search: showingSearch = true
        case .addBooks: library.pickBooks()
        case .scanFolder: library.refreshSource()
        case .resume: commands.resume()
        case .shortcuts: showingShortcuts = true
        default: break
        }
    }

    private func openDocument(_ id: UUID) {
        openBook = id
        lastOpenedBook = id.uuidString
    }

    private func openResult(_ result: LibrarySearch.Hit.ID) {
        if openBook != result.book {
            library.flush()
        }
        if openBook != result.book || result.note != nil {
            readingFocus = false
        }
        requestedNote = result.note.map { NoteDestination(note: $0) }
        openDocument(result.book)
        showingSearch = false
    }
}
