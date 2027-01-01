import SwiftUI

extension SongTransition {
    var transitionLabel: String {
        switch self {
        case .gapless: L("Gapless", "Без пауз")
        case .crossfade: L("Crossfade", "Переход")
        case .automix: L("Automix", "Автомикс")
        }
    }
}

/// How songs follow each other.
struct MixingView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        WaveScrollPage {
            VStack(alignment: .leading, spacing: 12) {
                WaveSegments(options: SongTransition.allCases, selection: $settings.transition) { $0.transitionLabel }
                Text(note(for: settings.transition)).font(.footnote).foregroundStyle(Color.waveSecondary)
            }
            switch settings.transition {
            case .gapless: EmptyView()
            case .crossfade:
                ConnectedGroup(title: L("Crossfade", "Плавный переход"), footer: L(
                    "Silence at the end of a song is skipped, so you hear all of it. Short songs get a shorter one.",
                    "Тишина в конце трека пропускается, чтобы переход был слышен целиком. Для коротких треков переход короче."
                )) {
                    LengthRow(length: $settings.crossfade, range: 1...12)
                }
            case .automix:
                ConnectedGroup(title: L("Length", "Длительность"), footer: settings.automixLength == nil
                    ? L("Longer when two songs fit well, shorter when they don’t.", "Чем лучше сочетаются треки, тем дольше длится переход.")
                    : settings.matchesBeats ? L(
                        "Mixes on the beat are rounded to whole bars.",
                        "При синхронизации ритма длительность перехода округляется до целого числа тактов."
                    ) : nil) {
                    Toggle(L("Automatic", "Автоматически"), isOn: Binding { settings.automixLength == nil } set: { settings.automixLength = $0 ? nil : 12 }).waveToggle()
                    if let length = settings.automixLength {
                        LengthRow(length: Binding { length } set: { settings.automixLength = $0 }, range: 4...30)
                    }
                }
                ConnectedGroup(footer: L(
                    "Brings the next song to the tempo of this one when they are close, then lets it return to its own. Without it, songs only fade.",
                    "Если темпы треков близки, следующий трек подстраивается под текущий, а затем возвращается к своему темпу. Если отключить эту функцию, меняется только громкость."
                )) {
                    Toggle(L("Match the Beat", "В такт"), isOn: $settings.matchesBeats).waveToggle()
                }
            }
            if let mix = services.player.lastMix {
                VStack(alignment: .leading, spacing: 12) {
                    WaveSectionTitle(mix.isRunning ? L("Right Now", "Сейчас") : L("Last Mix", "Последний переход"))
                    MixDetail(mix: mix)
                }
            }
        }
        .navigationTitle(L("Between Songs", "Переходы между треками"))
        .navigationBarTitleDisplayMode(.inline)
        .animation(.snappy, value: settings.transition)
        .animation(.snappy, value: settings.automixLength == nil)
    }

    private func note(for transition: SongTransition) -> String {
        switch transition {
        case .gapless: L("Songs follow each other without a pause.", "Треки звучат без пауз.")
        case .crossfade: L(
            "Songs fade into each other. Albums played in order stay as they are.",
            "Треки плавно сменяют друг друга. При прослушивании альбома по порядку переходы не меняются."
        )
        case .automix: L(
            "Listens ahead and mixes songs like a DJ. Albums played in order stay as they are.",
            "Qwave заранее анализирует треки и сводит их как диджей. При прослушивании альбома по порядку переходы не меняются."
        )
        }
    }
}

private struct LengthRow: View {
    @Binding var length: Double
    let range: ClosedRange<Double>

    var body: some View {
        let text = Duration.seconds(length).formatted(.units(allowed: [.seconds], width: .wide).locale(QwaveLanguage.current.locale))
        VStack(spacing: 0) {
            ValueRow(title: L("Length", "Длительность")) {
                Text(text).monospacedDigit().foregroundStyle(Color.waveSecondary).contentTransition(.numericText(value: length))
            }
            Slider(value: $length, in: range, step: 1) {
                Text(L("Length", "Длительность"))
            } minimumValueLabel: {
                Text(range.lowerBound.formatted(.number.locale(QwaveLanguage.current.locale)))
            } maximumValueLabel: {
                Text(range.upperBound.formatted(.number.locale(QwaveLanguage.current.locale)))
            }
            .font(.footnote)
            .foregroundStyle(Color.waveSecondary)
            .accessibilityValue(text)
            .padding(.bottom, 6)
        }
        .sensoryFeedback(.selection, trigger: length)
    }
}
