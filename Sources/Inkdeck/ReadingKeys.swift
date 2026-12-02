import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ReadingKeys: NSViewRepresentable {
    enum Scope: CaseIterable, Hashable {
        case app, shelf, reader, search, noteEditor

        var title: String {
            switch self {
            case .app: L10n.text("Приложение")
            case .shelf: L10n.text("Полка")
            case .reader: L10n.text("Чтение")
            case .search: L10n.text("Поиск")
            case .noteEditor: L10n.text("Заметка")
            }
        }
    }

    enum Action: Equatable {
        case search, addBooks, scanFolder, shortcuts, focusShelf, resume
        case toggleFocus, leaveFocus, step(Int), scroll(Int), first, last, goToLocation, find, returnToReading
        case desk, bookmark, backToShelf, note, highlight, toggleNotes, shiftNote(Int)

        var repeats: Bool {
            switch self {
            case .step, .scroll: true
            default: false
            }
        }
    }

    struct Key {
        let code: UInt16
        let modifiers: NSEvent.ModifierFlags

        init(_ code: Int, _ modifiers: NSEvent.ModifierFlags = []) {
            self.code = UInt16(code)
            self.modifiers = modifiers
        }
    }

    struct Shortcut: Identifiable {
        let id: String
        let title: String
        let scope: Scope
        let action: Action?
        let keys: [Key]

        init(_ id: String, _ title: String, _ scope: Scope, _ action: Action? = nil, keys: Key...) {
            self.id = id
            self.title = title
            self.scope = scope
            self.action = action
            self.keys = keys
        }
    }

    static let shortcuts: [Shortcut] = [
        .init("⌘K", "Поиск по библиотеке", .app, .search, keys: Key(kVK_ANSI_K, .command)),
        .init("⌘O", "Добавить книги…", .app, .addBooks, keys: Key(kVK_ANSI_O, .command)),
        .init("⌘R", "Проверить папку с книгами", .app, .scanFolder, keys: Key(kVK_ANSI_R, .command)),
        .init("⇧⌘R", "Продолжить чтение", .app, .resume, keys: Key(kVK_ANSI_R, [.shift, .command])),
        .init("⇧⌘/", "Горячие клавиши", .app, .shortcuts, keys: Key(kVK_ANSI_Slash, [.shift, .command])),
        .init("⌘F", "Поиск по полке", .shelf, .focusShelf, keys: Key(kVK_ANSI_F, .command)),
        .init("⌘F", "Поиск по тексту книги", .reader, .find, keys: Key(kVK_ANSI_F, .command)),
        .init("⌘G", "Перейти по номеру…", .reader, .goToLocation, keys: Key(kVK_ANSI_G, .command)),
        .init("←", "Предыдущая страница или раздел", .reader, .step(-1), keys: Key(kVK_LeftArrow)),
        .init("→", "Следующая страница или раздел", .reader, .step(1), keys: Key(kVK_RightArrow)),
        .init("⇧Space / PgUp", "Прокрутить вверх", .reader, .scroll(-1),
              keys: Key(kVK_Space, .shift), Key(kVK_PageUp)),
        .init("Space / PgDn", "Прокрутить вниз", .reader, .scroll(1),
              keys: Key(kVK_Space), Key(kVK_PageDown)),
        .init("Home", "К началу книги", .reader, .first, keys: Key(kVK_Home)),
        .init("End", "К концу книги", .reader, .last, keys: Key(kVK_End)),
        .init("⌥⌘←", "Назад к чтению", .reader, .returnToReading, keys: Key(kVK_LeftArrow, [.option, .command])),
        .init("⌘[", "К полке", .reader, .backToShelf, keys: Key(kVK_ANSI_LeftBracket, .command)),
        .init("F", "Фокус", .reader, .toggleFocus, keys: Key(kVK_ANSI_F)),
        .init("Esc", "Выйти из режима фокуса", .reader, .leaveFocus, keys: Key(kVK_Escape)),
        .init("B", "Поставить или убрать закладку", .reader, .bookmark, keys: Key(kVK_ANSI_B)),
        .init("⌘N", "+ Заметка", .reader, .note, keys: Key(kVK_ANSI_N, .command)),
        .init("⇧⌘H", "Выделить", .reader, .highlight, keys: Key(kVK_ANSI_H, [.shift, .command])),
        .init("⇧⌘N", "Показать или скрыть заметки", .reader, .toggleNotes,
              keys: Key(kVK_ANSI_N, [.shift, .command])),
        .init("⌥⌘↑", "Предыдущая заметка", .reader, .shiftNote(-1),
              keys: Key(kVK_UpArrow, [.option, .command])),
        .init("⌥⌘↓", "Следующая заметка", .reader, .shiftNote(1),
              keys: Key(kVK_DownArrow, [.option, .command])),
        .init("⇧⌘D", "Стол читателя", .reader, .desk, keys: Key(kVK_ANSI_D, [.shift, .command])),
        .init("↑ / ↓", "Выбрать результат", .search),
        .init("↵", "Открыть результат", .search),
        .init("Esc", "Закрыть", .search),
        .init("⌘↵", "Сохранить", .noteEditor)
    ]

    static func action(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, scope: Scope,
                       inFocusMode: Bool = false, editing: Bool = false, control: Bool = false) -> Action? {
        let modifiers = modifiers.intersection([.command, .control, .option, .shift])
        // Plain reading keys belong to the editor or focused control when one has focus.
        if scope == .reader, !modifiers.contains(.command), editing || control { return nil }
        let action = shortcuts.first {
            $0.scope == scope && $0.keys.contains { $0.code == keyCode && $0.modifiers == modifiers }
        }?.action
        if action == .leaveFocus, !inFocusMode { return nil }
        return action
    }

    let scope: Scope
    var inFocusMode = false
    var blocked: Bool
    let perform: (Action) -> Void

    func makeNSView(context: Context) -> Listener { Listener() }

    func updateNSView(_ view: Listener, context: Context) {
        view.binding = self
    }

    static func dismantleNSView(_ view: Listener, coordinator: ()) {
        view.stop()
        view.binding = nil
    }

    final class Listener: NSView {
        var binding: ReadingKeys?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let binding, let window, event.window === window,
                      !binding.blocked, window.attachedSheet == nil,
                      let action = ReadingKeys.action(keyCode: event.keyCode, modifiers: event.modifierFlags,
                                                      scope: binding.scope, inFocusMode: binding.inFocusMode,
                                                      editing: window.firstResponder is NSTextView,
                                                      control: window.firstResponder is NSControl)
                else { return event }
                if !event.isARepeat || action.repeats { binding.perform(action) }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
