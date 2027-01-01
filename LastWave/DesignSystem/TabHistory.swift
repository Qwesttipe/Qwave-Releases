enum AppTab: String, CaseIterable, Hashable {
    case home, search, stats, library
}

/// A tab's NavigationStack owns its pushed screens. Only root pages use this trail.
struct TabHistory {
    private var trail: [AppTab] = [.home]
    var current: AppTab { trail.last ?? .home }

    mutating func visit(_ tab: AppTab) {
        guard tab != current else { return }
        if tab == .home {
            trail = [.home]
        } else {
            // Moving a tab to the end also bounds the trail by the number of tabs.
            trail.removeAll { $0 == tab }
            trail.append(tab)
        }
    }

    mutating func back() {
        if trail.count > 1 { trail.removeLast() }
    }

    static func clearsSearch(query: String, focused: Bool) -> Bool {
        focused || !query.isEmpty
    }
}
