import Foundation

enum QwaveLanguage: String, Sendable {
    case ru, en

    static var initial: Self {
        Locale.preferredLanguages.first?.hasPrefix("ru") == true ? .ru : .en
    }

    static var current: Self {
        UserDefaults.standard.string(forKey: "QwaveInterfaceLanguage").flatMap(Self.init(rawValue:)) ?? initial
    }

    var locale: Locale { Locale(identifier: rawValue) }
}

func L(_ english: String, _ russian: String) -> String {
    QwaveLanguage.current == .ru ? russian : english
}

/// Russian noun for a count, independent of the device language.
func LCount(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let count = n.magnitude % 100
    if (11...14).contains(count) { return many }
    switch count % 10 {
    case 1: return one
    case 2...4: return few
    default: return many
    }
}

// Catalog headings sometimes survive a language switch in preloaded pages.
// Keep these aliases scoped to service-generated labels.
private enum CollectionLabels {
    static let pairs = [
        "Listen again": "Послушать снова", "Listen Again": "Послушать снова",
        "Quick picks": "Быстрый выбор", "Quick Picks": "Быстрый выбор",
        "Mixed for you": "Миксы для вас", "Your mixes": "Ваши миксы",
        "Your music": "Ваша музыка", "For you": "Для вас", "Your favorites": "Ваши любимые треки",
        "Made for you": "Специально для вас", "Recommended for you": "Рекомендуем вам",
        "Discover Mix": "Микс открытий", "My Supermix": "Мой супермикс", "Supermix": "Супермикс",
        "New Release Mix": "Микс новинок", "My Mix": "Мой микс", "My Likes": "Мне нравится",
        "Liked Songs": "Любимые треки", "Your likes": "Мне нравится",
        "Favorites": "Избранное", "Your top songs": "Ваши популярные треки",
        "Your playlists": "Ваши плейлисты", "Your library": "Ваша медиатека",
        "Recently played": "Недавно прослушано", "Recently added": "Недавно добавлено",
        "New releases": "Новинки", "New albums & singles": "Новые альбомы и синглы",
        "New music videos": "Новые клипы", "Recommended playlists": "Рекомендуемые плейлисты",
        "Recommended albums": "Рекомендуемые альбомы", "Recommended music videos": "Рекомендуемые клипы",
        "Popular songs": "Популярные треки", "Top songs": "Лучшие треки",
        "Top music videos": "Лучшие клипы", "Trending": "В тренде", "Charts": "Чарты",
        "Moods & genres": "Настроения и жанры", "Moods & moments": "Настроения и моменты",
        "Genres": "Жанры", "Similar artists": "Похожие исполнители",
        "Fans might also like": "Вам также могут понравиться", "More like this": "Похожая музыка",
        "From your library": "Из вашей медиатеки", "From the community": "От сообщества",
        "From your subscriptions": "Из ваших подписок", "Your shows": "Ваши подкасты",
        "New episodes": "Новые выпуски", "Your episodes": "Ваши выпуски",
        "Continue listening": "Продолжить прослушивание", "Episodes for later": "Выпуски на потом",
        "Popular podcasts": "Популярные подкасты", "Podcasts": "Подкасты",
        "Albums": "Альбомы", "Singles": "Синглы", "Songs": "Треки", "Videos": "Клипы",
        "Artists": "Исполнители", "Featured on": "С участием", "Playlists": "Плейлисты",
        "Community playlists": "Плейлисты сообщества", "Featured playlists": "Подборки редакции",
        "Radio": "Радио", "Start radio": "Включить радио", "Explore": "Обзор",
        "Workout": "Тренировка", "Relax": "Отдых", "Focus": "Концентрация",
        "Commute": "В дороге", "Energy": "Энергия", "Chill": "Расслабление",
        "Party": "Вечеринка", "Sleep": "Сон", "Romance": "Романтика",
        "Feel good": "Хорошее настроение", "Sad": "Грусть", "Upbeat": "Бодрая музыка",
        "Today": "Сегодня", "Yesterday": "Вчера", "This week": "На этой неделе",
        "Last week": "На прошлой неделе", "Earlier": "Ранее"
    ]
    static let forward = Dictionary(pairs.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
    static let reverse = Dictionary(pairs.sorted { $0.key > $1.key }.map { ($0.value.lowercased(), $0.key) },
                                    uniquingKeysWith: { first, _ in first })
}

func localizedCollectionTitle(_ raw: String) -> String {
    let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let ru = QwaveLanguage.current == .ru
    if let value = (ru ? CollectionLabels.forward : CollectionLabels.reverse)[title.lowercased()] {
        return value
    }
    for (en, russian) in [("My Mix ", "Мой микс "), ("Daily Mix ", "Микс дня "), ("Mix ", "Микс "),
                          ("More like ", "Похоже на "), ("Similar to ", "Похоже на "),
                          ("More from ", "Ещё от "), ("Because you listened to ", "Вы слушали "),
                          ("Based on ", "На основе "), ("Related to ", "Похожие на ")] {
        let prefix = ru ? en : russian
        if title.lowercased().hasPrefix(prefix.lowercased()) {
            return (ru ? russian : en) + title.dropFirst(prefix.count)
        }
    }
    for (en, russian) in [(" Mix", ": микс"), (" Radio", ": радио")] {
        let suffix = ru ? en : russian
        if title.lowercased().hasSuffix(suffix.lowercased()), title.count > suffix.count {
            return String(title.dropLast(suffix.count)) + (ru ? russian : en)
        }
    }
    return raw
}
