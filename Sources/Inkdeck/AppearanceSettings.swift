import SwiftUI

struct AppearanceSettings: View {
    @AppStorage(BackgroundStyle.storageKey) private var style: BackgroundStyle = .none
    @AppStorage(BackgroundRate.storageKey) private var rate: BackgroundRate = .fps30
    @AppStorage(BackgroundStyle.intensityKey) private var intensity = 1.0
    @AppStorage(PaperTheme.storageKey) private var paperTheme: PaperTheme = .light

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("[ Оформление ]"))
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .accessibilityAddTraits(.isHeader)

            DeckColor.ink
                .overlay { BackgroundCanvas(style: style, time: 1.4, intensity: intensity).accessibilityHidden(true) }
                .overlay(alignment: .bottomLeading) {
                    Text("> \(style.title)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(DeckColor.muted)
                        .padding(10)
                }
                .overlay(Rectangle().strokeBorder(DeckColor.rule))
                .frame(height: 120)

            Picker(L10n.text("Фон"), selection: $style) {
                ForEach(BackgroundStyle.allCases) { background in Text(background.title).tag(background) }
            }
            .pickerStyle(.menu)
            HStack(spacing: 10) {
                Slider(value: $intensity, in: 0...1, step: 0.05) { Text(L10n.text("Тише")) }
                    .accessibilityValue(intensity.formatted(.percent.precision(.fractionLength(0))))
                Text(intensity, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                    .frame(width: 42, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .disabled(style == .none)
            .help(L10n.text("При низкой интенсивности фон виден в основном по краям."))
            Picker(L10n.text("Частота"), selection: $rate) {
                ForEach(BackgroundRate.allCases) { fps in Text("\(fps.rawValue) FPS").tag(fps) }
            }
            .pickerStyle(.segmented)
            .disabled(style == .none)

            Text(L10n.text("Это верхний предел. Фактическая частота зависит от экрана и macOS."))
                .font(.system(size: 11))
                .foregroundStyle(DeckColor.muted)

            Divider()
            Picker(L10n.text("Страница книги"), selection: $paperTheme) {
                ForEach(PaperTheme.allCases) { theme in Text(theme.title).tag(theme) }
            }
            .pickerStyle(.segmented)
        }
        .padding(22)
        .frame(width: 470)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.panel)
        .preferredColorScheme(.dark)
        .tint(DeckColor.type)
    }
}
