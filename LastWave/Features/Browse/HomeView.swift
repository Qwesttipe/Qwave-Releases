import Observation
import SwiftUI

struct HomeView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    /// Nil until the first page is there.
    @State private var model: HomeModel?
    @State private var selectedMix: ArtistMix?
    @State private var discovery = HomeDiscovery()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.sectionGap) {
                Greeting()
                HomeRecommendations(local: discovery, model: model, selectedMix: $selectedMix)
                let seeds = InfiniteRadio.seeds(liked: services.library.liked, history: services.library.history, on: .now)
                if !seeds.isEmpty { InfiniteRadio(seeds: seeds).padding(.horizontal, Metrics.margin) }
                QuickAccess()
                if let model { shelves(model) } else { loader }
            }
            .padding(.top, Metrics.gridGap)
            .padding(.bottom, Metrics.sectionGap)
            .readableWidth()
        }
        .refreshable { await model?.refresh() }
        .onChange(of: DiscoveryInputs(services.library), initial: true) { _, inputs in
            discovery = inputs.recommendations()
        }
        // YouTube Music's page follows what was played, also elsewhere.
        .onChange(of: scenePhase) { if scenePhase == .active, model?.isOld == true { Task { await model?.refresh() } } }
        // Another account has another Home page.
        .onChange(of: services.accounts.account(for: .youTube)) { Task { await model?.refresh() } }
        .tabScreen()
        // Names the page for the back button's menu.
        .navigationTitle(L("Home", "Главная"))
        .navigationDestination(item: $selectedMix) { ArtistMixView(mix: $0) }
    }

    private var loader: some View {
        let catalog = services.catalog
        return LoadingView {
            try await catalog.home(continuation: nil)
        } content: { page in
            Color.clear.onAppear { model = HomeModel(page: page, catalog: catalog) }
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.detailArtwork)
    }

    @ViewBuilder
    private func shelves(_ model: HomeModel) -> some View {
        ForEach(model.shelves) { ShelfView(shelf: $0) }
        if let next = model.continuation {
            ZStack {
                if model.hasFailed {
                    Button(L("Try Again", "Повторить")) { Task { await model.loadMore() } }.secondaryAction()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
            .task(id: next) { await model.loadMore() }
        } else if model.shelves.isEmpty {
            ContentUnavailableView(L("Nothing Here Yet", "Здесь пока пусто"), systemImage: "music.note.house",
                                   description: Text(L("Pull down to try again.", "Потяните вниз, чтобы обновить страницу.")))
        }
    }
}

private struct Greeting: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 12) {
                WaveMark()
                    .fill(.primary)
                    .aspectRatio(WaveMark.ratio, contentMode: .fit)
                    .frame(height: Metrics.minTapTarget)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Qwave")
                        .waveFont(.display)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day().locale(QwaveLanguage.current.locale))
                        .font(.subheadline)
                        .foregroundStyle(Color.waveSecondary)
                }
                Spacer(minLength: 0)
                if services.hasProfile {
                    NavigationLink(value: Route.settings) { ProfilePicture(side: Metrics.minTapTarget) }
                        .buttonStyle(WaveCardStyle())
                        .accessibilityLabel(L("Settings", "Настройки"))
                } else {
                    NavigationLink(value: Route.settings) { Label(L("Settings", "Настройки"), systemImage: "gearshape.fill") }
                        .buttonStyle(WaveCircleStyle(isGlass: true))
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
    }

}

/// A station made of songs the listener knows and ones like them, on a poster in the colours of the first cover.
struct InfiniteRadio: View {
    let seeds: [Track]

    @Environment(AppServices.self) private var services
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isStarting = false
    @State private var starts = 0

    /// Up to three songs. The first is another liked song every day, or the last one played when nothing is liked.
    static func seeds(liked: [Track], history: [HistoryEntry], on date: Date) -> [Track] {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        let recent = Array(liked.prefix(20))
        let start = recent.isEmpty ? 0 : day % recent.count
        let known = Array(recent[start...]) + Array(recent[..<start]) + history.prefix(50).map(\.track)
        var seeds: [Track] = []
        // Two songs of one album would show the same cover twice.
        for track in known where seeds.count < 3 && !seeds.contains(where: { $0.id == track.id || $0.artworkURL == track.artworkURL }) {
            seeds.append(track)
        }
        return seeds
    }

    /// The first song, then its radio with the other songs woven in.
    static func station(seeds: [Track], radio: [Track]) -> [Track] {
        var station = radio.filter { track in !seeds.contains { $0.id == track.id } }
        for (index, seed) in seeds.dropFirst().enumerated() { station.insert(seed, at: min(station.count, 3 + index * 4)) }
        return Array(seeds.prefix(1)) + station
    }

    var body: some View {
        CoverColors(url: seeds.first?.artworkURL) { tint in
            Button(action: play) {
                Group {
                    if sizeClass == .regular, !typeSize.isAccessibilitySize {
                        HStack(spacing: Metrics.sectionGap) {
                            words
                            fan
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            if !typeSize.isAccessibilitySize { fan.frame(maxWidth: .infinity) }
                            words
                        }
                    }
                }
                .padding(Metrics.margin)
                .posterCard(tint.poster, isMoving: services.player.isPlaying)
            }
            .buttonStyle(WaveCardStyle())
        }
        .disabled(isStarting)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(L("Play Infinite Radio", "Включить бесконечное радио"))
        .accessibilityValue(startsWith)
        .accessibilityAction { play() }
        .sensoryFeedback(.impact(weight: .light), trigger: starts)
    }

    private var startsWith: String { L("Starts with ", "Сначала играет ") + (seeds.first?.title ?? "") }

    private var fan: some View { CoverFan(tracks: seeds) }

    private var words: some View {
        HStack(spacing: Metrics.gridGap) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Infinite Radio", "Бесконечное радио")).waveFont(.display).lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.7)
                Text(startsWith).font(.subheadline).foregroundStyle(.primary.opacity(0.8)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
            .foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "play.fill")
                .font(.system(size: 22, weight: .bold))
                .opacity(isStarting ? 0 : 1)
                .overlay { if isStarting { ProgressView().tint(Color.waveOnAccent) } }
                .foregroundStyle(Color.waveOnAccent)
                .frame(width: 58, height: 58)
                .background(Color.waveAccent, in: .circle)
        }
    }

    private func play() {
        guard !isStarting, let first = seeds.first else { return }
        isStarting = true
        starts += 1
        Task {
            // Without an answer the known songs still play, and autoplay may carry on from them.
            let radio = (try? await services.catalog.radio(for: first)) ?? []
            services.player.play(Self.station(seeds: seeds, radio: radio), shuffled: false)
            isStarting = false
        }
    }
}

private struct QuickAccess: View {
    @Environment(\.libraryArtists) private var libraryArtists
    @Environment(AppServices.self) private var services
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 132

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WaveSectionTitle(L("Quick Access", "Быстрый доступ")).padding(.horizontal, Metrics.margin)
            if sizeClass == .regular {
                tiles(width: nil).padding(.horizontal, Metrics.margin)
            } else {
                ScrollView(.horizontal) { tiles(width: width) }
                    .scrollIndicators(.hidden)
                    .safeAreaPadding(.horizontal, Metrics.margin)
            }
        }
    }

    private func tiles(width: CGFloat?) -> some View {
        let library = services.library
        return HStack(spacing: 12) {
            tile(L("Liked Songs", "Любимые"), "heart.fill", .pink, library.liked.count.formatted(), .likedSongs, width)
            tile(L("Artists", "Исполнители"), "music.mic", .teal, libraryArtists.count.formatted(.number.locale(QwaveLanguage.current.locale)), .savedArtists, width)
            tile(L("History", "История"), "clock.fill", .indigo, library.history.count.formatted(), .history, width)
            tile(L("Albums", "Альбомы"), "square.stack.fill", .orange, library.savedAlbums.count.formatted(), .savedAlbums, width)
        }
    }

    private func tile(_ title: String, _ symbol: String, _ color: Color, _ detail: String, _ route: Route, _ width: CGFloat?) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 10) {
                QuietField(color: color)
                    .frame(height: 76)
                    .overlay { Image(systemName: symbol).font(.title2.weight(.semibold)).accessibilityHidden(true) }
                    .clipShape(.rect(cornerRadius: Metrics.cardRadius - 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.footnote).foregroundStyle(Color.waveSecondary)
                }
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .padding([.horizontal, .bottom], 4)
            }
            .waveCard(padding: 10)
        }
        .buttonStyle(.plain)
        .frame(width: width)
    }
}

/// A system colour made calm enough to carry primary text in both appearances.
struct QuietField: View {
    let color: Color

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let (near, far) = scheme == .dark
            ? (color.blended(with: .black, by: 0.45), color.blended(with: .black, by: 0.65))
            : (color.blended(with: .white, by: 0.75), color.blended(with: .white, by: 0.55))
        LinearGradient(colors: [near, far], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

@MainActor
@Observable
final class HomeModel {
    private(set) var shelves: [Shelf] = []
    /// Token of the next page; nil at the end.
    private(set) var continuation: String?
    private(set) var hasFailed = false

    var isOld: Bool { loadedAt.timeIntervalSinceNow < -30 * 60 }

    @ObservationIgnored private var loadedAt = Date.now
    @ObservationIgnored private let catalog: any MusicCatalog
    @ObservationIgnored private var usedTokens: Set<String> = []

    init(page: HomePage, catalog: any MusicCatalog) {
        self.catalog = catalog
        add(page)
    }

    func loadMore() async {
        guard let token = continuation else { return }
        hasFailed = false
        do {
            let page = try await catalog.home(continuation: token)
            // Pulling to refresh may have started the list over meanwhile.
            if continuation == token { add(page) }
        } catch {
            if !Task.isCancelled, continuation == token { hasFailed = true }
        }
    }

    /// Keeps what is on screen when it fails.
    func refresh() async {
        guard let page = try? await catalog.home(continuation: nil) else { return }
        loadedAt = .now
        shelves = []
        usedTokens = []
        hasFailed = false
        add(page)
    }

    private func add(_ page: HomePage) {
        var seen = Set(shelves.map(\.id))
        shelves += page.shelves.filter { !$0.items.isEmpty && seen.insert($0.id).inserted }
        // A token seen before would load the same pages forever.
        continuation = page.continuation.flatMap { usedTokens.insert($0).inserted ? $0 : nil }
    }
}
