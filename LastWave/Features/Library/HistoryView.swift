import SwiftUI

extension LibraryStoring {
    var recentSongs: [Track] { mostRecentSongs(in: history.lazy.map(\.track)) }
}

struct RecentSongsView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        let tracks = services.library.recentSongs
        TrackPlaybackList(tracks: tracks)
            .overlay {
                if tracks.isEmpty {
                    ContentUnavailableView(
                        L("No Recent Songs", "Недавних треков пока нет"), systemImage: "clock",
                        description: Text(L("Your last 20 songs will appear here.",
                                            "Здесь появятся последние 20 прослушанных треков."))
                    )
                }
            }
            .navigationTitle(L("Recent", "Недавнее"))
    }
}

struct HistoryView: View {
    @Environment(AppServices.self) private var services
    @State private var filter = ""
    @State private var isClearing = false

    var body: some View {
        let history = services.library.history
        let days = historyDays(history, filter: filter)
        let shown = days.flatMap(\.entries)
        Group {
            if history.isEmpty {
                ContentUnavailableView(
                    L("No History", "История пуста"), systemImage: "clock",
                    description: Text(L("Songs you play will appear here.", "Здесь появятся треки, которые вы слушали."))
                )
            } else {
                List {
                    if filter.isEmpty {
                        PlayButtons(tracks: shown.map(\.track))
                    }
                    ForEach(days) { day in
                        ListHeading(title(of: day.id))
                        ForEach(Array(day.entries.enumerated()), id: \.element.id) { index, entry in
                            TrackRow(track: entry.track) {
                                services.player.play(shown.map(\.track), startingAt: shown.firstIndex { $0.id == entry.id } ?? 0)
                            }
                            .cardRow(index: index, count: day.entries.count, isPadded: true)
                        }
                    }
                }
                .waveList()
                .overlay {
                    if days.isEmpty { ContentUnavailableView.search(text: filter) }
                }
                .songFilter($filter, count: history.count)
                .toolbar {
                    Button(L("Clear", "Очистить")) { isClearing = true }
                        .confirmationDialog(L("Clear your listening history?", "Очистить историю прослушиваний?"), isPresented: $isClearing, titleVisibility: .visible) {
                            Button(L("Clear History", "Очистить историю"), role: .destructive) { services.historySync.clear() }
                            Button(L("Cancel", "Отмена"), role: .cancel) {}
                        } message: {
                            if services.accounts.account(for: .youTube) != nil { Text(L("Your history on YouTube Music stays.", "История в YouTube Music сохранится.")) }
                        }
                }
            }
        }
        .wavePage()
        .navigationTitle(L("History", "История"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(of day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return L("Today", "Сегодня") }
        if Calendar.current.isDateInYesterday(day) { return L("Yesterday", "Вчера") }
        return day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(QwaveLanguage.current.locale))
    }
}
