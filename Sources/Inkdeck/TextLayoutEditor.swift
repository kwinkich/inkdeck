import SwiftUI

struct TextLayoutEditor: View {
    @State private var draft: BookTextLayout
    let apply: (BookTextLayout) -> Void

    init(layout: BookTextLayout, apply: @escaping (BookTextLayout) -> Void) {
        _draft = State(initialValue: layout.clamped)
        self.apply = apply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("Настройки текста")).font(.headline)
                Text(L10n.text("Только для этой книги"))
                    .font(.subheadline)
                    .foregroundStyle(DeckColor.muted)
            }
            control(L10n.text("Размер текста"), value: $draft.scale, range: BookTextLayout.scaleRange, step: 5,
                    display: "\(Int(draft.scale))%")
            control(L10n.text("Ширина колонки"), value: $draft.width, range: BookTextLayout.widthRange, step: 1,
                    display: "\(Int((draft.width / BookTextLayout.standard.width * 100).rounded()))%")
            control(L10n.text("Межстрочный интервал"), value: $draft.spacing, range: BookTextLayout.spacingRange, step: 1,
                    display: (draft.spacing / 100).formatted(.number.precision(.fractionLength(2))))
            HStack {
                Button(L10n.text("Сбросить")) { draft = .standard }
                    .buttonStyle(DeckButton())
                    .disabled(draft == .standard)
                Spacer()
                Button(L10n.text("Применить")) { apply(draft) }
                    .buttonStyle(DeckButton(strong: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 290)
    }

    private func control(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                         display: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text(display)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step) { Text(label) }
                .labelsHidden()
                .accessibilityValue(display)
        }
    }
}
