import SwiftUI

struct SettingsView: View {
    private static let project = URL(string: "https://github.com/Qwesttipe/Qwave-Releases")
    private static let source = URL(string: "https://github.com/Clash-Projects/LastWave-iOS")
    private static let license = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")
    private static let fontLicense = URL(string: "https://openfontlicense.org")

    @Environment(AppServices.self) private var services
    @AppStorage("QwaveInterfaceLanguage") private var interfaceLanguage = QwaveLanguage.initial.rawValue

    var body: some View {
        @Bindable var settings = services.settings
        WaveScrollPage {
            ProfileCard()
            ConnectedGroup(title: "Qwave") {
                ValueRow(title: L("Language", "Язык")) {
                    Picker(L("Language", "Язык"), selection: $interfaceLanguage) {
                        Text("English").tag("en")
                        Text("Русский").tag("ru")
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                WaveSectionTitle(L("Appearance", "Оформление"))
                WaveSegments(options: AppearanceMode.allCases, selection: $settings.appearance) { $0.appearanceLabel }
            }
            ConnectedGroup(
                title: L("Audio", "Звук"),
                footer: L("YouTube Music · Autoplay continues the queue with similar songs.", "YouTube Music · Автовоспроизведение продолжит очередь похожими треками.")
            ) {
                QualityRow(title: L("Wi-Fi Streaming", "Качество по Wi-Fi"), quality: $settings.wifiQuality)
                QualityRow(title: L("Cellular Streaming", "Качество в мобильной сети"), quality: $settings.cellularQuality)
                RouteRow(title: L("Equalizer", "Эквалайзер"), value: equalizerSummary(settings.equalizer), route: .equalizer)
                RouteRow(
                    title: L("Headphones", "Наушники"),
                    value: settings.headphones.isEmpty ? L("None", "Нет") : settings.headphones.count.formatted(.number.locale(QwaveLanguage.current.locale)),
                    route: .headphones
                )
                RouteRow(title: L("Between Songs", "Переходы между треками"), value: settings.transition.transitionLabel, route: .mixing)
                Toggle(L("Normalize Volume", "Выравнивание громкости"), isOn: $settings.normalizeLoudness).waveToggle()
                Toggle(L("Autoplay", "Автовоспроизведение"), isOn: $settings.autoplay).waveToggle()
            }
            ConnectedGroup(title: L("Lyrics", "Текст песни"), footer: LyricsReadingRows.footer) { LyricsReadingRows(settings: settings) }
            ConnectedGroup(title: L("Jam", "Джем"), footer: L("Listen to the same songs with others at the same time.", "Слушайте одни и те же треки одновременно с друзьями.")) {
                RouteRow(title: L("Room", "Комната"), value: services.jam.room.map { $0.name.isEmpty ? $0.code : $0.name } ?? L("None", "Нет"), route: .jam)
            }
            BackupGroup()
            ConnectedGroup(
                title: L("About", "О приложении"),
                footer: L(
                    "Qwave is based on LastWave iOS. Free software under GNU GPL version 3. Provided without warranty.",
                    "Qwave создан на основе LastWave iOS. Свободное ПО под лицензией GNU GPL версии 3. Предоставляется без гарантий."
                )
            ) {
                ValueRow(title: L("Version", "Версия")) { Text(version).foregroundStyle(Color.waveSecondary) }
                if let project = Self.project { LinkRow(title: "Qwave · GitHub", url: project) }
                if let source = Self.source { LinkRow(title: "LastWave iOS · GitHub", url: source) }
                if let license = Self.license { LinkRow(title: L("License", "Лицензия"), url: license) }
                if let fontLicense = Self.fontLicense { LinkRow(title: L("Google Sans Flex License", "Лицензия Google Sans Flex"), url: fontLicense) }
            }
        }
        .navigationTitle(L("Settings", "Настройки"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func equalizerSummary(_ equalizer: EqualizerSettings) -> String {
        equalizer.isEnabled ? EqualizerPreset.matching(equalizer.gains)?.name ?? L("Custom", "Свои настройки") : L("Off", "Выкл.")
    }
}

private extension AppearanceMode {
    var appearanceLabel: String {
        switch self {
        case .system: L("System", "Системное")
        case .light: L("Light", "Светлое")
        case .dark: L("Dark", "Тёмное")
        }
    }
}

struct RouteRow: View {
    let title: String
    let value: String
    let route: Route
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button { navigator.open(route) } label: {
            ValueRow(title: title) {
                HStack(spacing: 8) {
                    Text(value)
                    Image(systemName: "chevron.right").font(.footnote.bold()).accessibilityHidden(true)
                }
                .foregroundStyle(Color.waveSecondary)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LinkRow: View {
    let title: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            ValueRow(title: title) {
                Image(systemName: "arrow.up.right").font(.footnote.bold()).foregroundStyle(Color.waveSecondary).accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct QualityRow: View {
    let title: String
    @Binding var quality: AudioQuality

    var body: some View {
        ValueRow(title: title) {
            Menu {
                Picker(title, selection: $quality) {
                    ForEach([AudioQuality.low, .high]) { Text($0.title).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(quality.title)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .waveChip()
            }
            .accessibilityLabel(title)
            .accessibilityValue(quality.title)
        }
    }
}
