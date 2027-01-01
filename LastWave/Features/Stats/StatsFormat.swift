import Foundation

extension StatsRange {
    var title: String {
        switch self {
        case .today: L("Today", "Сегодня")
        case .week: L("Week", "Неделя")
        case .month: L("Month", "Месяц")
        case .year: L("Year", "Год")
        }
    }

    var periodTitle: String {
        switch self {
        case .today: title
        case .week: L("This Week", "Эта неделя")
        case .month: L("This Month", "Этот месяц")
        case .year: L("This Year", "Этот год")
        }
    }

    var previousTitle: String {
        switch self {
        case .today: L("yesterday", "вчера")
        case .week: L("last week", "на прошлой неделе")
        case .month: L("last month", "в прошлом месяце")
        case .year: L("last year", "в прошлом году")
        }
    }

    /// The name of one bar of the timeline in full.
    func barTitle(_ start: Date) -> String {
        switch self {
        case .today: start.formatted(.dateTime.hour().minute().locale(QwaveLanguage.current.locale))
        case .week, .month: start.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(QwaveLanguage.current.locale))
        case .year: start.formatted(.dateTime.month(.wide).year().locale(QwaveLanguage.current.locale))
        }
    }
}

extension ListeningStats.DayPart {
    var title: String {
        switch self {
        case .morning: L("Morning", "Утро")
        case .afternoon: L("Afternoon", "День")
        case .evening: L("Evening", "Вечер")
        case .night: L("Night", "Ночь")
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .afternoon: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    /// Who listens mostly then.
    var listener: String {
        switch self {
        case .morning: L("Early Bird", "Жаворонок")
        case .afternoon: L("Daylight Listener", "Музыка днём")
        case .evening: L("Evening Listener", "Музыка по вечерам")
        case .night: L("Night Owl", "Сова")
        }
    }
}

extension ListeningStats {
    /// "12% more than by this time last month"; nil when there is nothing to compare with.
    var changeText: String? {
        guard let change else { return nil }
        let moment = L("by this time \(range.previousTitle)", "к этому времени \(range.previousTitle)")
        if abs(change) < 0.005 {
            return L(
                "As \(comparesTime ? "much" : "many plays") as \(moment)",
                "Столько же \(comparesTime ? "времени" : "прослушиваний"), сколько \(moment)"
            )
        }
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)).locale(QwaveLanguage.current.locale))
        return L(
            "\(percent) \(change > 0 ? "more" : comparesTime ? "less" : "fewer")\(comparesTime ? "" : " plays") than \(moment)",
            "\(comparesTime ? "Времени" : "Прослушиваний") на \(percent) \(change > 0 ? "больше" : "меньше"), чем \(moment)"
        )
    }
}

/// "3h 20m", or "3 hours, 20 minutes" for VoiceOver.
func listeningTime(_ seconds: TimeInterval, isSpoken: Bool = false) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: isSpoken ? .wide : .narrow).locale(QwaveLanguage.current.locale))
}

/// "1 play", "1,204 plays".
func counted(_ count: Int, _ noun: String) -> String {
    let label = noun == "day" ? L(count == 1 ? "day" : "days", LCount(count, "день", "дня", "дней")) : playNoun(count)
    return "\(count.formatted(.number.locale(QwaveLanguage.current.locale))) \(label)"
}

func playNoun(_ count: Int) -> String {
    L(count == 1 ? "play" : "plays", LCount(count, "прослушивание", "прослушивания", "прослушиваний"))
}

/// `minutes` for "9:00 PM" in a sentence, without them for "9 PM" on an axis.
func hourName(_ hour: Int, minutes: Bool = true) -> String {
    // Any day on which clocks do not change will do.
    guard let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_000_000_000)) else {
        return "\(hour)"
    }
    return minutes ? date.formatted(.dateTime.hour().minute().locale(QwaveLanguage.current.locale)) : date.formatted(.dateTime.hour().locale(QwaveLanguage.current.locale))
}
