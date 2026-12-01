import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ReadingKeys: NSViewRepresentable {
    enum Action: Equatable {
        case toggleFocus, step(Int), scroll(Int), first, last, goToLocation, find, returnToReading, resume, desk, bookmark

        init?(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, inFocusMode: Bool, onShelf: Bool) {
            let modifiers = modifiers.intersection([.command, .control, .option, .shift])
            if onShelf {
                guard keyCode == UInt16(kVK_ANSI_R), modifiers == [.command, .shift] else { return nil }
                self = .resume
                return
            }
            switch (Int(keyCode), modifiers) {
            case (kVK_ANSI_G, .command): self = .goToLocation
            case (kVK_ANSI_F, .command): self = .find
            case (kVK_ANSI_D, [.command, .shift]): self = .desk
            case (kVK_LeftArrow, [.command, .option]): self = .returnToReading
            case (kVK_Space, .shift): self = .scroll(-1)
            case (_, _) where !modifiers.isEmpty: return nil
            case (kVK_LeftArrow, _): self = .step(-1)
            case (kVK_RightArrow, _): self = .step(1)
            case (kVK_PageUp, _): self = .scroll(-1)
            case (kVK_PageDown, _), (kVK_Space, _): self = .scroll(1)
            case (kVK_Home, _): self = .first
            case (kVK_End, _): self = .last
            case (kVK_ANSI_F, _): self = .toggleFocus
            case (kVK_ANSI_B, _): self = .bookmark
            case (kVK_Escape, _) where inFocusMode: self = .toggleFocus
            default: return nil
            }
        }

        var repeats: Bool {
            switch self {
            case .step, .scroll: return true
            default: return false
            }
        }
    }

    var inFocusMode: Bool
    var blocked: Bool
    var onShelf = false
    let perform: (Action) -> Void

    func makeNSView(context: Context) -> Listener { Listener() }

    func updateNSView(_ view: Listener, context: Context) {
        view.inFocusMode = inFocusMode
        view.blocked = blocked
        view.onShelf = onShelf
        view.perform = perform
    }

    static func dismantleNSView(_ view: Listener, coordinator: ()) {
        view.stop()
        view.perform = nil
    }

    final class Listener: NSView {
        var inFocusMode = false
        var blocked = false
        var onShelf = false
        var perform: ((Action) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window, event.window === window, !blocked, window.attachedSheet == nil,
                      onShelf || (!(window.firstResponder is NSTextView) && !(window.firstResponder is NSControl)),
                      let perform, let action = Action(keyCode: event.keyCode, modifiers: event.modifierFlags,
                                                       inFocusMode: inFocusMode, onShelf: onShelf)
                else { return event }
                if !event.isARepeat || action.repeats { perform(action) }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
