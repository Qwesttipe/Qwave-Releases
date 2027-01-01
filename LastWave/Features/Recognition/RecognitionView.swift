import SwiftUI

/// Finds out which song is playing nearby.
struct RecognitionView: View {
    private enum Stage {
        case ready, listening
        /// The track is nil when YouTube Music doesn't have the song.
        case found(RecognizedSong, Track?)
        case failed(String)
    }

    @Environment(AppServices.self) private var services
    @State private var stage = Stage.ready
    @State private var search: Task<Void, Never>?

    private var isListening: Bool { if case .listening = stage { true } else { false } }

    var body: some View {
        WaveScrollPage {
            VStack(spacing: Metrics.sectionGap) {
                button
                switch stage {
                case .ready:
                    message(L("What's Playing?", "Что играет?"), L("Tap the microphone and point your iPhone at the music.", "Нажмите на микрофон и направьте iPhone к источнику музыки."))
                case .listening:
                    message(L("Listening", "Слушаю"), L("This takes up to 12 seconds.", "Это займёт до 12 секунд."))
                case .found(let song, let track):
                    result(song, track)
                case .failed(let problem):
                    message(L("No Luck", "Не удалось распознать трек"), problem)
                }
                Text(L("A fingerprint of the sound is sent to Shazam. The recording itself stays on this iPhone and isn't saved.", "В Shazam отправляется цифровой отпечаток звука. Сама запись остаётся на iPhone и не сохраняется."))
                    .font(.footnote)
                    .foregroundStyle(Color.waveSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Metrics.sectionGap)
        }
        .navigationTitle(L("Name a Song", "Узнать песню"))
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(trigger: isListening) { _, isOn in isOn ? .start : .stop }
        .onDisappear(perform: stop)
    }

    private var button: some View {
        Button(isListening ? L("Stop", "Остановить") : L("Listen", "Распознать"), systemImage: isListening ? "waveform" : "mic.fill") { isListening ? stop() : listen() }
            .buttonStyle(WaveCircleStyle(side: 160, isProminent: true))
            .symbolEffect(.variableColor.iterative, isActive: isListening)
            .background {
                if isListening {
                    Circle().fill(Color.waveAccent.opacity(0.15))
                        .phaseAnimator([1.0, 1.35]) { $0.scaleEffect($1) } animation: { _ in .easeInOut(duration: 0.9) }
                }
            }
            .padding(28)
    }

    private func message(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).waveFont(.title).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Color.waveSecondary)
        }
        .multilineTextAlignment(.center)
    }

    private func result(_ song: RecognizedSong, _ track: Track?) -> some View {
        VStack(spacing: 12) {
            Artwork(url: song.artworkURL ?? track?.artworkURL, side: Metrics.cardArtwork)
            message(song.title, [song.artist, song.album].compactMap(\.self).joined(separator: " • "))
            if let track {
                Button(L("Play", "Слушать"), systemImage: "play.fill") { services.player.play([track], startingAt: 0) }
                    .buttonStyle(WavePillStyle(fillsWidth: true))
                TrackRow(track: track) { services.player.play([track], startingAt: 0) }.connectedRow(index: 0, count: 1)
            } else {
                Text(L("YouTube Music doesn't seem to have this song.", "Похоже, в YouTube Music нет этого трека.")).foregroundStyle(Color.waveSecondary)
            }
        }
    }

    private func listen() {
        // The app would hear itself.
        services.player.pause()
        stage = .listening
        search = Task {
            do {
                let song = try await services.recognizer.recognize()
                let row = ImportedRow(title: song.title, artist: song.artist, album: song.album)
                let track = try? await SongFinder(catalog: services.catalog).find(row)
                if !Task.isCancelled { stage = .found(song, track) }
            } catch {
                if !Task.isCancelled { stage = .failed(displayError(error)) }
            }
        }
    }

    private func stop() {
        search?.cancel()
        if isListening { stage = .ready }
    }
}
