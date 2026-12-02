import SwiftUI

struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("[ \(L10n.text("Горячие клавиши").uppercased()) ]")
                    .font(.system(size: 18, weight: .heavy, design: .monospaced))
                    .tracking(-0.5)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("⇧⌘/")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Rectangle().fill(DeckColor.rule).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(ReadingKeys.Scope.allCases, id: \.self) { scope in
                        let shortcuts = ReadingKeys.shortcuts.filter { $0.scope == scope }
                        if !shortcuts.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(scope.title.uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .tracking(1.4)
                                    .foregroundStyle(DeckColor.muted)
                                ForEach(shortcuts) { shortcut in
                                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                                        Text(shortcut.id)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(DeckColor.type)
                                            .frame(width: 128, alignment: .leading)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                        Text(L10n.text(shortcut.title))
                                            .font(.system(size: 13))
                                            .foregroundStyle(DeckColor.type)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityLabel("\(shortcut.id), \(L10n.text(shortcut.title))")
                                }
                            }
                        }
                    }
                }
                .padding(22)
            }

            Rectangle().fill(DeckColor.rule).frame(height: 1)

            HStack(spacing: 12) {
                Text(L10n.text("Работают в русской и английской раскладке."))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                Spacer()
                Button(L10n.text("Закрыть")) { dismiss() }
                    .buttonStyle(DeckButton())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 560, height: 590)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.ink)
    }
}
