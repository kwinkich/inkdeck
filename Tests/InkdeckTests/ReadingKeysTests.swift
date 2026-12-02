import AppKit
import Carbon.HIToolbox
import Testing
@testable import Inkdeck

@Suite struct ReadingKeysTests {
    @Test func appShortcutsUsePhysicalKeys() {
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_K), modifiers: .command, scope: .app) == .search)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_O), modifiers: .command, scope: .app) == .addBooks)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_R), modifiers: .command, scope: .app) == .scanFolder)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_R), modifiers: [.command, .shift],
                                   scope: .app) == .resume)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_Slash), modifiers: [.command, .shift],
                                   scope: .app) == .shortcuts)
    }

    @Test func readerShortcutsUsePhysicalKeys() {
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_F), modifiers: .command,
                                   scope: .reader) == .find)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_N), modifiers: .command,
                                   scope: .reader) == .note)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_H), modifiers: [.command, .shift],
                                   scope: .reader) == .highlight)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_LeftBracket), modifiers: .command,
                                   scope: .reader) == .backToShelf)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_D), modifiers: [.command, .shift],
                                   scope: .reader) == .desk)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_LeftArrow), modifiers: [.command, .option],
                                   scope: .reader) == .returnToReading)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_UpArrow), modifiers: [.command, .option],
                                   scope: .reader) == .shiftNote(-1))
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_DownArrow), modifiers: [.command, .option],
                                   scope: .reader) == .shiftNote(1))
    }

    @Test func plainReaderKeysYieldToTextInputAndControls() {
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_F), modifiers: [], scope: .reader,
                                   editing: true) == nil)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_Space), modifiers: [], scope: .reader,
                                   control: true) == nil)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_F), modifiers: .command, scope: .reader,
                                   editing: true) == .find)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_F), modifiers: [], scope: .reader) == .toggleFocus)
    }

    @Test func escapeLeavesFocusOnlyInFocusMode() {
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_Escape), modifiers: [], scope: .reader,
                                   inFocusMode: false) == nil)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_Escape), modifiers: [], scope: .reader,
                                   inFocusMode: true) == .leaveFocus)
    }

    @Test func shelfAndScopesStaySeparate() {
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_F), modifiers: .command,
                                   scope: .shelf) == .focusShelf)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_K), modifiers: .command,
                                   scope: .shelf) == nil)
        #expect(ReadingKeys.action(keyCode: UInt16(kVK_ANSI_K), modifiers: .command,
                                   scope: .reader) == nil)
    }
}
