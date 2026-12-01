import AppKit
import SwiftUI

@main
struct InkdeckApp: App {
    @NSApplicationDelegateAdaptor(InkdeckDelegate.self) private var delegate
    @StateObject private var commands = AppCommands()

    var body: some Scene {
        Window("Inkdeck", id: "inkdeck") {
            ContentView(library: delegate.library, commands: commands)
        }
        .defaultSize(width: 1080, height: 740)
        .commands { InkdeckCommands(library: delegate.library, commands: commands) }
        Settings { AppearanceSettings() }
    }
}

@MainActor
final class AppCommands: ObservableObject {
    @Published private(set) var searchToken = 0
    @Published private(set) var focusToken = 0
    @Published private(set) var resumeToken = 0

    func search() { searchToken &+= 1 }
    func toggleFocus() { focusToken &+= 1 }
    func resume() { resumeToken &+= 1 }
}

private struct InkdeckCommands: Commands {
    @ObservedObject var library: LibraryStore
    var commands: AppCommands

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Проверить обновления…") {
                if let url = URL(string: "https://github.com/kwinkich/inkdeck/releases/latest") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Сайт и документация") {
                if let url = URL(string: "https://kwinkich.github.io/inkdeck/") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Сообщить о проблеме…") {
                if let url = URL(string: "https://github.com/kwinkich/inkdeck/issues") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("Добавить книги…") { library.pickBooks() }
                .keyboardShortcut("o")
            Button("Выбрать папку с книгами…") { library.pickSource() }
            Button("Проверить папку с книгами") { library.refreshSource() }
                .keyboardShortcut("r")
            Divider()
            Button("Поиск по библиотеке…") { commands.search() }
                .keyboardShortcut("k")
        }
        CommandMenu("Чтение") {
            Button("Продолжить чтение") { commands.resume() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Только текст") { commands.toggleFocus() }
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

    var body: some View {
        Group {
            if let book = library.books.first(where: { $0.id == openBook }) {
                ReaderView(library: library, book: book, showsAmbient: backgroundStyle != .none && backgroundIntensity > 0,
                           readingFocus: $readingFocus, requestedNote: requestedNote, searchIsOpen: showingSearch) {
                    library.flush()
                    openBook = nil
                    requestedNote = nil
                    readingFocus = false
                }
                .id(book.id)
            } else {
                ShelfView(library: library, showSearch: { showingSearch = true },
                          lastBook: UUID(uuidString: lastOpenedBook), open: openDocument)
            }
        }
        .frame(minWidth: 780, minHeight: 500)
        .background { AmbientBackground(style: readingFocus ? .none : backgroundStyle) }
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
