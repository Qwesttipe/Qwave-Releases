import SwiftUI

/// What is shown below the lines, by line ID, and why something is missing.
struct LyricsReading: Equatable {
    var romanized: [LyricLine.ID: String] = [:]
    var translated: [LyricLine.ID: String] = [:]
    var romanizedNote: String?
    var translatedNote: String?
}

/// Where the lyrics of a song come from, and how they read.
struct LyricsOptionsView: View {
    private enum Answer {
        case found(Lyrics), missing, failed

        var note: String {
            switch self {
            case .found(let lyrics):
                switch lyrics.sync {
                case .word: L("Word by word", "По словам")
                case .line: L("Line by line", "По строкам")
                case .none: L("Not timed", "Без синхронизации")
                }
            case .missing: L("No lyrics", "Нет текста")
            case .failed: L("Not answering", "Нет ответа")
            }
        }
    }

    let track: Track
    /// The lyrics on screen; nil without any.
    let shown: Lyrics?
    let reading: LyricsReading
    /// Nil returns to the automatic choice.
    let choose: (Lyrics?) -> Void

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var answers: [LyricsSource: Answer] = [:]

    private var notes: String {
        let notes = [reading.romanizedNote, reading.translatedNote].compactMap(\.self)
        return notes.isEmpty ? LyricsReadingRows.footer : notes.joined(separator: " ")
    }

    var body: some View {
        let isAutomatic = shown?.isChosen != true
        NavigationStack {
            WaveScrollPage {
                ConnectedGroup(footer: notes) { LyricsReadingRows(settings: services.settings) }
                ConnectedGroup(title: L("Source", "Источник"), footer: L("Your choice stays with this song.", "Выбор сохранится для этого трека.")) {
                    row(L("Automatic", "Автоматически"), isOn: isAutomatic) { choose(nil) } note: { Text(isAutomatic ? shown?.source ?? "" : "") }
                    ForEach(LyricsSource.allCases) { source in
                        let answer = answers[source]
                        row(source.title, isOn: !isAutomatic && shown?.source == source.title) {
                            if case .found(let lyrics) = answer { choose(lyrics) }
                        } note: {
                            if let answer { Text(answer.note) } else { ProgressView().accessibilityLabel(L("Checking", "Проверка")) }
                        }
                        .disabled(answer.map { if case .found = $0 { false } else { true } } ?? true)
                    }
                }
            }
            .navigationTitle(L("Lyrics Options", "Настройки текста"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done", "Готово")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task(id: track.id) { await check() }
    }

    private func row(_ title: String, isOn: Bool, action: @escaping () -> Void, @ViewBuilder note: () -> some View) -> some View {
        let note = note()
        return Button(action: action) {
            ValueRow(title: title) {
                HStack(spacing: 10) {
                    note.foregroundStyle(Color.waveSecondary)
                    Image(systemName: "checkmark").fontWeight(.semibold).opacity(isOn ? 1 : 0).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Asks every source at once; each row fills in as its answer arrives.
    private func check() async {
        answers = [:]
        let (provider, song) = (services.lyrics, track)
        await withTaskGroup(of: (LyricsSource, Answer).self) { group in
            for source in LyricsSource.allCases {
                group.addTask {
                    do {
                        return (source, try await provider.lyrics(for: song, from: source).map(Answer.found) ?? .missing)
                    } catch {
                        return (source, .failed)
                    }
                }
            }
            for await (source, answer) in group where !Task.isCancelled { answers[source] = answer }
        }
    }
}

/// The same switches here and in Settings.
struct LyricsReadingRows: View {
    static var footer: String {
        L("Romanized lyrics show how lines in other scripts sound. Google makes both from the text of the lyrics.", "Транслитерация показывает, как произносятся строки на другом языке. Google использует текст песни для транслитерации и перевода.")
    }

    @Bindable var settings: AppSettings

    var body: some View {
        Toggle(L("Romanized Lyrics", "Текст латиницей"), isOn: $settings.showRomanizedLyrics).waveToggle()
        Toggle(L("Translated Lyrics", "Перевод текста"), isOn: $settings.translatesLyrics).waveToggle()
        if settings.translatesLyrics {
            ValueRow(title: L("Translate To", "Язык перевода")) {
                Menu {
                    Picker(L("Translate To", "Язык перевода"), selection: $settings.lyricsLanguage) {
                        Text(L("Device Language", "Язык устройства")).tag("")
                        ForEach(LyricsLanguage.all) { Text($0.name).tag($0.id) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(language)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .waveChip()
                }
                .accessibilityLabel(L("Translate To", "Язык перевода"))
                .accessibilityValue(language)
            }
        }
    }

    private var language: String { LyricsLanguage.all.first { $0.id == settings.lyricsLanguage }?.name ?? L("Device Language", "Язык устройства") }
}
