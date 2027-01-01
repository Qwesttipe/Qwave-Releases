import Foundation

/// What tells one recording from another.
struct SongIdentity: Sendable {
    var title: String
    var artist: String
    var album: String
    /// In whole seconds; 0 when unknown.
    var duration: Int

    init(title: String, artist: String, album: String = "", duration: TimeInterval = 0) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = (1..<86_400).contains(duration) ? Int(duration) : 0
    }

    init(_ track: Track) {
        self.init(
            title: track.title,
            artist: track.artists.map(\.name).joined(separator: ", "),
            album: track.album?.title ?? "",
            duration: track.duration ?? 0
        )
    }
}

/// Decides whether a search hit is the wanted recording. Ported from the Kotlin app, whose rules come from
/// real mismatches; a wrong song is worse than none.
enum SongMatcher {
    struct TitleParts {
        var words: [String] = []
        /// "live", "remix", "hindi" and the like, plus who remixed it.
        var versions: Set<String> = []
        /// Other words around the title, such as the film it is from.
        var context: Set<String> = []

        var core: String { words.joined() }
    }

    // MARK: Search

    /// Search texts to try, best first.
    static func queries(for song: SongIdentity) -> [String] {
        let artist = nonEmpty(cleanForSearch(song.artist), or: song.artist)
        let title = nonEmpty(cleanForSearch(song.title), or: song.title)
        let parsed = parse(song.title, artist: artist, album: song.album)
        let searchable = nonEmpty((parsed.words + parsed.versions.sorted()).joined(separator: " "), or: title)
        let head = parse(song.title, artist: artist, album: song.album, headIsTitle: true)
        // Catalogues want "Don't", not "dont", and find nothing for a query with " - " in it.
        let punctuated = dashes.replacing(in: title, with: " ")

        let artists = artistSeparators.split(artist).map(cleanForSearch).filter { !$0.isEmpty }
        let primary = artists.first ?? ""
        let albumLanguages = albumVersions(song.album).intersection(languages)

        var queries: [String] = []
        if !primary.isEmpty {
            if albumLanguages.count == 1, let language = albumLanguages.first, !searchable.contains(language) {
                queries.append("\(searchable) \(primary) \(language)")
            }
            queries.append("\(searchable) \(primary)")
            queries.append("\((head.words + head.versions.sorted()).joined(separator: " ")) \(primary)")
            queries.append("\(punctuated) \(primary)")
        }
        if artists.count > 1 { queries.append("\(searchable) \(artists[1])") }
        queries.append(searchable)
        if artist != primary { queries.append("\(searchable) \(artist)") }
        if parsed.core.utf16.count >= 4 { queries.append(foldTransliteration(searchable)) }

        var seen: Set<String> = []
        return queries.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    // MARK: Scoring

    /// Nil when `found` is a different recording.
    static func score(_ found: SongIdentity, for song: SongIdentity, importing: Bool = false) -> Int? {
        let artist = nonEmpty(cleanForSearch(song.artist), or: song.artist)
        let got = parse(found.title, artist: found.artist, album: found.album)
        // "Film - Song" and "Song - Remix" look alike: when the usual reading misses, take the head as the title.
        var wanted = parse(song.title, artist: artist, album: song.album)
        if wanted.core != got.core {
            let other = parse(song.title, artist: artist, album: song.album, headIsTitle: true)
            if other.core == got.core { wanted = other }
        }
        guard !wanted.core.isEmpty, !got.core.isEmpty else { return nil }

        // Version words must agree both ways. Only "reprise" and "version" may be extra, on strict terms below.
        let wantedVersions = wanted.versions.union(albumVersions(song.album).intersection(languages))
        let foundAlbumVersions = albumVersions(found.album)
        let gotVersions = got.versions
            .union(foundAlbumVersions.union(spokenLanguages(in: found.album)).intersection(wantedVersions))
            .union(foundAlbumVersions.subtracting(albumNeutralVersions))
        let extra = gotVersions.subtracting(wantedVersions)
        guard wantedVersions.isSubset(of: gotVersions), extra.isSubset(of: softVersions) else { return nil }

        let ignoreInCredits: Set<String> = importing ? [] : ["cover"]
        let wantedKinds = kinds(in: song.title, artist: artist).union(kinds(in: song.album).subtracting(ignoreInCredits))
        let gotKinds = kinds(in: found.title, artist: artist)
            .union(kinds(in: found.album).union(kinds(in: found.artist)).subtracting(ignoreInCredits))
        guard gotKinds.isSubset(of: wantedKinds) else { return nil }

        let isExact = wanted.core == got.core
        let offBy = song.duration > 0 && found.duration > 0 ? abs(song.duration - found.duration) : nil
        if importing, !isExact, (offBy ?? Int.max) > 2 { return nil }
        let isPhonetic = foldTransliteration(wanted.core) == foldTransliteration(got.core)
        let distance = isExact ? 0 : editDistance(wanted.core, got.core)
        let shortest = min(wanted.core.utf16.count, got.core.utf16.count)
        guard isExact || isPhonetic || (shortest >= 7 && distance <= (shortest >= 14 ? 2 : 1)) else { return nil }

        let isArtistMatch: Bool
        var fullCredits = false
        if importing {
            let credits = compareCredits(song.artist, found.artist)
            guard credits != .different else { return nil }
            // A solo hit must not win a duet search on the strength of the title alone.
            if credits == .missing, (offBy ?? Int.max) > 2, albumScore(song.album, found.album) != 500 { return nil }
            fullCredits = credits == .full
            if let offBy, offBy > 12 { return nil }
            isArtistMatch = true
        } else {
            isArtistMatch = isSameArtist(artist, found.artist)
        }
        if !isArtistMatch {
            // Labels, composers and channels often stand in for the singer: then only a same-length master will do.
            guard isExact || isPhonetic, let offBy, offBy <= 2,
                  isRecordLabel(artist) || sharesContext(wanted, got, album: song.album, foundAlbum: found.album)
            else { return nil }
        }
        if !extra.isEmpty, !isArtistMatch || (offBy ?? 0) > 5 { return nil }

        let wantedLanguages = spokenLanguages(in: "\(song.title) \(song.album)")
        let gotLanguages = spokenLanguages(in: "\(found.title) \(found.album)")
        if !wantedLanguages.isEmpty, !gotLanguages.isEmpty, wantedLanguages.isDisjoint(with: gotLanguages) { return nil }

        let tolerance = isArtistMatch ? (isExact ? 45 : 35) : 2
        if let offBy, offBy > tolerance { return nil }

        var score = 1_000 - distance * 30
        score += isExact ? 400 : isPhonetic ? 200 : 0
        score += isArtistMatch ? 300 : -300
        if fullCredits { score += 200 }
        if !wanted.context.isDisjoint(with: got.context) { score += 200 }
        // A single is named after its song. The same recording on an album is as good, and often the better master.
        let isSingle = normalize(cleanForSearch(song.album)) == normalize(cleanForSearch(song.title))
        let albumPoints = albumScore(song.album, found.album)
        score += isSingle ? min(max(albumPoints, 0), 100) : albumPoints
        if let offBy { score += (tolerance - offBy) * 5 }
        if !extra.isEmpty { score -= 400 }
        return score
    }

    private static func albumScore(_ wanted: String, _ found: String) -> Int {
        let wanted = normalize(cleanForSearch(wanted))
        let found = normalize(cleanForSearch(found))
        if wanted.isEmpty || found.isEmpty { return 0 }
        if wanted == found { return 500 }
        if wanted.contains(found) || found.contains(wanted) { return 300 }
        func words(_ album: String) -> Set<String> { Set(album.split(separator: " ").map(String.init).filter { $0.utf16.count > 1 }) }
        func numbers(_ album: String) -> Set<Substring> { Set(album.split(separator: " ").filter { $0.allSatisfy(\.isNumber) }) }
        let shared = words(wanted).intersection(words(found)).count
        let count = words(wanted).count
        let numbersClash = !numbers(wanted).isEmpty && !numbers(found).isEmpty && numbers(wanted) != numbers(found)
        return !numbersClash && count > 0 && shared >= min(2, count) && shared * 2 >= count ? 150 : -100
    }

    static func sharesContext(_ wanted: TitleParts, _ got: TitleParts, album: String, foundAlbum: String) -> Bool {
        func words(_ text: String) -> Set<String> {
            Set(normalize(text).split(separator: " ").map(String.init).filter { $0.utf16.count > 2 })
        }
        if !wanted.context.isDisjoint(with: got.context) { return true }
        if !wanted.context.isDisjoint(with: words(foundAlbum)) || !got.context.isDisjoint(with: words(album)) { return true }
        // A single is named after its song, so an album that only repeats the title proves nothing.
        let title = Set(wanted.words + got.words)
        func albumWords(_ album: String) -> Set<String> {
            Set(bareWords(album.lowercased(), alsoSplittingAt: "-").filter {
                $0.utf16.count > 2 && !title.contains($0) && !noiseWords.contains($0)
            })
        }
        return !albumWords(album).isDisjoint(with: albumWords(foundAlbum))
    }

    // MARK: Titles

    /// `headIsTitle` reads "Head - Tail" as Spotify writes it ("Help! - Remastered 2009"), unless the head is the artist.
    static func parse(_ raw: String, artist: String = "", album: String = "", headIsTitle: Bool = false) -> TitleParts {
        var parts = TitleParts()
        var text = raw.lowercased().replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "$", with: "s")

        // Video titles put the song first: "Vaaroon Forever (Official Video) | Mirzapur | Shreya Ghoshal".
        // Later segments are context, and versions only when they hold nothing but version words.
        let hasPipes = text.contains("|")
        let segments = text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if hasPipes, !segments.isEmpty {
            let titleIndex = segments.firstIndex { !isOnlyArtistOrAlbum($0, artist: artist, album: album) } ?? 0
            for (index, segment) in segments.enumerated() where index != titleIndex {
                if isOnlyVersion(segment) {
                    classify(segment, into: &parts)
                } else {
                    parts.context.formUnion(segmentWords(segment).filter { $0.utf16.count > 2 && !noiseWords.contains($0) })
                }
            }
            text = segments[titleIndex]
        }

        // Bracketed asides, innermost first.
        for _ in 0..<3 {
            let asides = brackets.matches(in: text)
            if asides.isEmpty { break }
            for aside in asides { classify(aside[1], into: &parts) }
            text = brackets.replacing(in: text, with: " ")
        }
        if let open = text.firstIndex(where: { $0 == "(" || $0 == "[" }) {
            classify(String(text[open...]), into: &parts)
            text = String(text[..<open])
        }

        for _ in 0..<3 {
            guard let dash = dashes.firstMatch(in: text) else { break }
            let head = text[..<dash.range.lowerBound].trimmingCharacters(in: .whitespaces)
            let tail = text[dash.range.upperBound...].trimmingCharacters(in: .whitespaces)
            if head.isEmpty || tail.isEmpty { break }
            // A hyphen inside a word ("Где-то") is punctuation, not a title separator.
            if dash[0] == "-", !isName(head, artist: artist, album: ""), !isMetadata(tail) {
                text.replaceSubrange(dash.range, with: " ")
                continue
            }
            let keepsHead = (headIsTitle && !isName(head, artist: artist, album: ""))
                || (!isName(head, artist: artist, album: album) && (isName(tail, artist: artist, album: album) || isMetadata(tail)))
            classify(keepsHead ? tail : head, into: &parts)
            text = keepsHead ? head : tail
        }

        text = featuring.replacing(in: text, with: " ")
        parts.words = bareWords(text).filter { $0 != "and" }
        // Some titles are entirely symbolic (e.g. ∞). Keep the exact symbol instead of an empty key.
        if parts.words.isEmpty, text.rangeOfCharacter(from: .symbols) != nil {
            parts.words = [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        while parts.words.count > 1, let last = parts.words.last, trailingNoise.contains(last) { parts.words.removeLast() }
        if hasPipes {
            // "Heeriye (Official Video) Jasleen Royal ft Arijit Singh | ..." appends the singer to the song.
            let singer = Set(segmentWords(artist.lowercased())).subtracting(["and"])
            while parts.words.count > 1, let last = parts.words.last, singer.contains(last) { parts.words.removeLast() }
        }
        return parts
    }

    private static func albumVersions(_ album: String) -> Set<String> {
        album.isEmpty ? [] : parse(album).versions
    }

    private static func classify(_ segment: String, into parts: inout TitleParts) {
        let words = bareWords(segment)
        if words.isEmpty || neutralSegments.contains(words.joined()) { return }
        let marks = words.filter(versionWords.contains)
        guard !marks.isEmpty else {
            parts.context.formUnion(words.filter { $0.utf16.count > 2 && !noiseWords.contains($0) })
            return
        }
        parts.versions.formUnion(marks)
        // Who remixed it is part of the version, or any remix would pass.
        if marks.contains(where: remixWords.contains) {
            parts.versions.formUnion(words.filter { $0.utf16.count > 2 && !noiseWords.contains($0) })
        }
    }

    private static func isOnlyArtistOrAlbum(_ segment: String, artist: String, album: String) -> Bool {
        let words = segmentWords(segment).filter { $0 != "and" }
        if words.isEmpty { return true }
        let known = Set(segmentWords(artist.lowercased()) + segmentWords(album.lowercased()))
        return words.allSatisfy(known.contains)
    }

    private static func isOnlyVersion(_ segment: String) -> Bool {
        let words = segmentWords(segment)
        return words.contains(where: versionWords.contains)
            && words.allSatisfy { versionWords.contains($0) || noiseWords.contains($0) || neutralSegments.contains($0) }
    }

    private static func isMetadata(_ segment: String) -> Bool {
        let words = bareWords(segment)
        if words.isEmpty || neutralSegments.contains(words.joined()) || words.contains(where: versionWords.contains) { return true }
        func isNoise(_ word: String) -> Bool { noiseWords.contains(word) || neutralSegments.contains(word) }
        // "2006 Remaster": a year next to a noise word is still a tag.
        return words.contains(where: isNoise) && words.allSatisfy { isNoise($0) || $0.allSatisfy(\.isNumber) }
    }

    private static func isName(_ text: String, artist: String, album: String) -> Bool {
        func overlaps(_ words: Set<String>, _ name: Set<String>) -> Bool {
            !words.isEmpty && !name.isEmpty && (words.isSubset(of: name) || name.isSubset(of: words))
        }
        let words = Set(bareWords(text))
        let artistWords = Set(bareWords(artist.lowercased()))
        return overlaps(words, artistWords)
            || overlaps(words, Set(bareWords(album.lowercased())))
            || artistSeparators.split(text).contains { overlaps(Set(bareWords($0)), artistWords) }
            || (!artist.isEmpty && artistEquivalent(text, artist))
    }

    // MARK: Artists

    /// Compare one entire name, never a search fragment or a fuzzy spelling.
    static func artistEquivalent(_ lhs: String, _ rhs: String, preserveSymbols: Bool = false) -> Bool {
        func key(_ value: String) -> String {
            // A channel name without the corroborating title of a song needs stricter evidence.
            let name = preserveSymbols ? value.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                                       : normalize(value).replacingOccurrences(of: " ", with: "")
            return name.replacingOccurrences(of: "ё", with: "е")
        }
        let left = key(lhs), right = key(rhs)
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right { return true }
        // Keep short initials and two distinct Cyrillic spellings distinct.
        guard min(left.count, right.count) >= 3 else { return false }
        return romanized(left) == right || romanized(right) == left
    }

    private static func romanized(_ name: String) -> String {
        name.map { russianLetters[$0] ?? String($0) }.joined()
    }

    /// One extra search spelling. The results still have to pass the normal identity checks.
    static func alternativeArtist(_ name: String) -> String? {
        let key = name.lowercased().replacingOccurrences(of: "ё", with: "е")
        guard (3...120).contains(key.count) else { return nil }
        if key.contains(where: { $0.isASCII && $0.isLetter }) {
            guard let other = key.applyingTransform(.latinToCyrillic, reverse: false),
                  other != key else { return nil }
            return other
        }
        let latin = romanized(key)
        return latin == key || latin.isEmpty ? nil : latin
    }

    static func hasRequestedArtists(_ names: String, in credits: String, exactly: Bool = false) -> Bool {
        let match = compareCredits(names, credits)
        return match == .full || (!exactly && match == .additional)
    }

    private enum CreditMatch { case full, additional, missing, different }

    private static func compareCredits(_ requested: String, _ found: String) -> CreditMatch {
        func names(_ text: String) -> [String] {
            let parts = artistSeparators.split(text).filter { !$0.isEmpty }
            return (parts.isEmpty ? [text] : parts).map(cleanForSearch).filter { !$0.isEmpty }
        }
        var wanted = names(requested)
        var got = names(found)
        // "и" also occurs in band names. Only split it with evidence of a collaboration.
        if wanted.count > 1 || got.count > 1 {
            wanted = wanted.flatMap { russianAnd.split($0) }
            got = got.flatMap { russianAnd.split($0) }
        }
        guard !wanted.isEmpty, !got.isEmpty else { return .different }
        let allWanted = wanted.allSatisfy { name in got.contains { artistEquivalent(name, $0) } }
        let allFound = got.allSatisfy { name in wanted.contains { artistEquivalent(name, $0) } }
        if allWanted { return allFound ? .full : .additional }
        return allFound ? .missing : .different
    }

    static func isSameArtist(_ wanted: String, _ found: String) -> Bool {
        let target = plainArtist(wanted)
        let other = plainArtist(found)
        if target.isEmpty || other.isEmpty { return false }
        if target == other { return true }
        let foundNames = artistNames(found)
        for name in artistNames(wanted) {
            for other in foundNames where name == other || isRun(name, in: other) || isRun(other, in: name) { return true }
        }
        let words = target.split(separator: " ").filter { $0.utf16.count > 1 }
        return !words.isEmpty && Set(words).isSubset(of: other.split(separator: " "))
    }

    private static func plainArtist(_ name: String) -> String {
        // "a r rahman" -> "ar rahman"
        initials.replacing(in: normalize(name), with: "$1").split(separator: " ")
            .filter { !artistNoise.contains(String($0)) }.joined(separator: " ")
    }

    private static func artistNames(_ text: String) -> Set<[String]> {
        let lowered = text.lowercased().replacingOccurrences(of: "$", with: "s")
        let joined = initials.replacing(in: dottedInitials.replacing(in: lowered, with: "$1"), with: "$1")
        return Set(artistSeparators.split(joined).map { name in
            bareWords(name).filter { $0.utf16.count > 1 && !artistNoise.contains($0) }
        }.filter { !$0.isEmpty })
    }

    /// Consecutive words of a longer name; one word alone proves nothing.
    private static func isRun(_ inner: [String], in outer: [String]) -> Bool {
        guard inner.count > 1, inner.count <= outer.count else { return false }
        return (0...(outer.count - inner.count)).contains { Array(outer[$0..<($0 + inner.count)]) == inner }
    }

    private static func isRecordLabel(_ artist: String) -> Bool {
        let name = normalize(artist).replacingOccurrences(of: " ", with: "")
        return recordLabels.contains { name == $0 || ($0.count >= 4 && name.contains($0)) }
    }

    // MARK: Text

    /// Lower case, Latin accents folded, everything but letters and digits turned to single spaces. Marks of
    /// other scripts stay, since kana, Hangul and Indic words fall apart without them.
    static func normalize(_ text: String) -> String {
        let folded = latinAccents.replacing(in: text.decomposedStringWithCanonicalMapping, with: "")
            .precomposedStringWithCompatibilityMapping.lowercased().replacingOccurrences(of: "$", with: "s")
        return notAlphanumeric.replacing(in: folded, with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func cleanForSearch(_ text: String) -> String {
        var text = text
        for (pattern, replacement) in searchNoise { text = pattern.replacing(in: text, with: replacement) }
        return spaces.replacing(in: text, with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func bareWords(_ text: String, alsoSplittingAt extra: String = "") -> [String] {
        let separators = ".·/" + extra
        return text.split { $0.isWhitespace || separators.contains($0) }.compactMap { word in
            let letters = String(String.UnicodeScalarView(word.unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
            return letters.isEmpty ? nil : letters
        }
    }

    private static func segmentWords(_ text: String) -> [String] { bareWords(text, alsoSplittingAt: ",:&+") }

    private static func nonEmpty(_ text: String, or fallback: String) -> String { text.isEmpty ? fallback : text }

    /// Spellings of one word that differ between romanisations.
    private static func foldTransliteration(_ text: String) -> String {
        transliterations.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private static func editDistance(_ first: String, _ second: String) -> Int {
        let first = Array(first.utf16), second = Array(second.utf16)
        var previous = Array(0...second.count)
        for (i, a) in first.enumerated() {
            var current = [i + 1]
            for (j, b) in second.enumerated() {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (a == b ? 0 : 1)))
            }
            previous = current
        }
        return previous[second.count]
    }

    private static func spokenLanguages(in text: String) -> Set<String> {
        var found = Set(scripts.filter { $0.0.isFound(in: text) }.map(\.1))
        for word in normalize(text).split(separator: " ").map(String.init) {
            if let name = languageAliases[word] { found.insert(name) } else if languages.contains(word) { found.insert(word) }
        }
        return found
    }

    /// Recordings that are never a stand-in for the original, whatever the credits say.
    private static func kinds(in text: String, artist: String = "") -> Set<String> {
        var text = text
        if !artist.isEmpty, let prefix = text.range(of: artist, options: [.caseInsensitive, .anchored]) {
            let rest = text[prefix.upperBound...].drop(while: \.isWhitespace)
            if let mark = rest.first, "-–—:".contains(mark) { text = String(rest.dropFirst()) }
        }
        let normal = normalize(text)
        return Set(kindPatterns.filter { $0.1.isFound(in: normal) }.map(\.0))
    }
}

// MARK: - Word lists

private extension SongMatcher {
    static let languages: Set<String> = [
        "telugu", "tamil", "hindi", "kannada", "malayalam", "punjabi", "marathi", "gujarati", "bengali", "bhojpuri", "odia", "oriya",
        "assamese", "urdu", "sanskrit", "haryanvi", "rajasthani", "nepali", "sinhala", "sinhalese", "english", "spanish", "espanol",
        "french", "francais", "german", "deutsch", "italian", "italiano", "portuguese", "portugues", "japanese", "korean", "chinese",
        "mandarin", "cantonese", "arabic", "turkish", "persian", "farsi", "russian", "indonesian", "malay", "thai", "vietnamese",
        "tagalog", "filipino",
    ]

    static let languageAliases = [
        "panjabi": "punjabi", "bangla": "bengali", "espanol": "spanish", "francais": "french", "deutsch": "german",
        "italiano": "italian", "portugues": "portuguese", "farsi": "persian", "sinhalese": "sinhala", "filipino": "tagalog",
    ]

    static let scripts: [(TextPattern, String)] = ([
        ("Telugu", "telugu"), ("Tamil", "tamil"), ("Kannada", "kannada"), ("Malayalam", "malayalam"), ("Gurmukhi", "punjabi"),
        ("Bengali", "bengali"), ("Gujarati", "gujarati"), ("Devanagari", "hindi"), ("Hangul", "korean"),
        ("Hiragana", "japanese"), ("Katakana", "japanese"),
    ] as [(String, String)]).map { (TextPattern("\\p{Script=\($0.0)}"), $0.1) }

    static let versionWords: Set<String> = languages.union([
        "remix", "remixes", "rmx", "refix", "flip", "bootleg", "mashup", "medley", "live", "concert", "unplugged", "acoustic",
        "instrumental", "instrumentals", "karaoke", "vocals", "vocal", "acapella", "acappella", "backing", "stems", "stem",
        "offvocal", "minus", "bgm", "tribute", "piano", "guitar", "violin", "cello", "lullaby", "ringtone", "8bit", "8d", "cover",
        "demo", "reprise", "remake", "rework", "extended", "edit", "version", "mix", "dub", "vip", "session", "sessions", "sped",
        "slowed", "reverb", "nightcore", "lofi", "orchestral", "symphonic", "part", "pt", "chapter", "atmos", "dolby", "spatial",
        "кавер", "ремикс", "микс", "караоке", "минус", "минусовка", "акустика", "лайв", "концерт", "демо",
        "ускоренная", "ускорено", "ускоренный", "замедленная", "замедлено", "замедленный", "инструментал",
        "カバー", "カラオケ", "リミックス", "ライブ", "アコースティック", "インスト", "バージョン", "歌ってみた", "踊ってみた", "弾いてみた",
        "翻唱", "现场", "混音", "커버", "라이브", "리믹스",
    ])

    static let softVersions: Set<String> = ["reprise", "version"]
    static let albumNeutralVersions = softVersions.union(languages).union(["part", "pt", "chapter", "atmos", "dolby", "spatial"])
    static let remixWords: Set<String> = ["remix", "remixes", "rmx", "refix", "flip", "bootleg", "rework", "vip", "edit", "mix", "ремикс", "микс"]

    static let neutralSegments: Set<String> = [
        "albumversion", "originalversion", "originalmix", "singleversion", "radioversion", "radioedit", "stereoversion", "monoversion",
        "studioversion", "fullversion", "standardversion", "explicitversion", "deluxeversion", "originaltrack", "audio",
        "officialaudio", "officialvideo", "musicvideo", "lyricvideo", "lyrics", "lyric", "visualizer", "4k", "hd",
    ]

    static let noiseWords: Set<String> = [
        "official", "video", "audio", "lyrics", "lyric", "lyrical", "visualizer", "song", "songs", "full", "music", "the", "and",
        "from", "feat", "ft", "featuring", "with", "new", "latest", "free", "download", "remaster", "remastered", "explicit", "clean",
        "bonus", "track", "deluxe", "original", "album", "single", "hd", "hq", "4k", "mp3", "ost", "soundtrack", "mv",
    ]

    static let trailingNoise: Set<String> = [
        "song", "songs", "video", "audio", "lyrics", "lyric", "lyrical", "official", "full", "hd", "hq", "4k", "mp3", "ost",
        "soundtrack", "mv", "track",
    ]

    static let artistNoise: Set<String> = ["the", "and", "feat", "ft", "featuring", "with", "x", "topic"]

    static let russianAnd = TextPattern(#"\s+и\s+"#, ignoringCase: true)
    static let russianLetters: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ж": "zh", "з": "z",
        "и": "i", "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p",
        "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch",
        "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
    ]

    static let recordLabels = [
        "tseries", "zeemusic", "sonymusic", "yrf", "yashrajfilms", "tips", "venus", "speedrecords", "saregama", "geetmp3",
        "whitehillmusic", "vyrl", "desimusicfactory", "eros", "adityamusic", "laharimusic", "sony", "universal", "warner",
    ]

    static let transliterations: [(String, String)] = [
        ("aa", "a"), ("ee", "i"), ("oo", "u"), ("th", "t"), ("dh", "d"), ("bh", "b"), ("kh", "k"), ("gh", "g"), ("sh", "s"),
        ("zh", "z"), ("ph", "f"), ("v", "w"), ("ll", "l"), ("tt", "t"), ("dd", "d"), ("pp", "p"), ("mm", "m"), ("nn", "n"),
        ("ss", "s"), ("rr", "r"), ("cc", "c"), ("yy", "y"),
    ]

    /// Matched against normalised text.
    static let kindPatterns: [(String, TextPattern)] = ([
        ("karaoke", #"\bkaraoke\b"#),
        ("instrumental", #"\binstrumentals?\b|\boff ?vocals?\b|\bminus ?(?:one|1)\b|\b(?:no|without) (?:vocals?|lyrics|singing)\b|\bbgm\b|\bbackground (?:music|score)\b|\btype beat\b"#),
        ("acapella", #"\ba ?capp?ella\b|\bvocals? only\b"#),
        ("backing", #"\bbacking\b|\bstems?\b"#),
        ("music-box", #"\bmusic box\b|\blullab(?:y|ies)\b|\b8 ?bit\b|\bringtone\b"#),
        ("8d", #"\b8d\b"#),
        ("solo-instrument", #"\b(?:piano|guitar|violin|cello|saxophone|sax) (?:version|cover|instrumental|solo)\b|\bsolo (?:piano|guitar|violin|cello)\b"#),
        ("orchestral", #"\borchestral\b|\bsymphonic\b"#),
        ("tribute", #"\btribute\b"#),
        ("cover", #"\b(?:cover|кавер)\b"#),
        ("remix", #"\b(?:remix|rmx|ремикс)\b"#),
        ("performance", #"\b(?:live (?:at|from|in|on)|in concert|концерт|лайв)\b"#),
        ("faster", #"\b(?:sped ?up|speed ?up|nightcore|ускоренн\p{L}*|ускорено)\b"#),
        ("slower", #"\b(?:slowed|замедленн\p{L}*|замедлено)\b"#),
    ] as [(String, String)]).map { ($0.0, TextPattern($0.1)) }

    static let latinAccents = TextPattern(#"(?<=\p{Script=Latin})\p{M}+"#)
    static let notAlphanumeric = TextPattern(#"[^\p{L}\p{N}\p{M}]+"#)
    static let spaces = TextPattern(#"\s+"#)
    static let brackets = TextPattern(#"[(\[]([^()\[\]]*)[)\]]"#)
    static let dashes = TextPattern(#"\s*[-–—:|]+\s*"#)
    static let featuring = TextPattern(#"\b(?:feat|ft|featuring)\b.*"#, ignoringCase: true)
    static let initials = TextPattern(#"\b([a-z])\s+(?=[a-z]\b)"#)
    static let dottedInitials = TextPattern(#"\b([a-z])\s*\.\s*(?=[a-z]\b)"#)
    static let artistSeparators = TextPattern(
        #"\s*(?:[,&/;·|×]|\band\b|\bx\b|\b(?:vs|feat|ft|featuring|with)\b\.?)\s*"#,
        ignoringCase: true
    )

    /// Applied in this order.
    static let searchNoise: [(TextPattern, String)] = ([
        // "Artist - Topic" channels
        (#"\s*[-–—]\s*topic\s*$|\s+topic\s*$"#, ""),
        (#"\s*\|.*$"#, ""),
        // Soundtrack credits
        (#"\s*[\[(]\s*(?:from\s+(?:the\s+)?(?:original\s+)?(?:motion\s+picture|movie|film|soundtrack)|soundtrack|ost)\s*(?:["“][^"”\r\n]+["”]|[^\])]+)?\s*[\])]\s*$|\s*[-–—|]\s*(?:from\s+(?:the\s+)?(?:original\s+)?(?:motion\s+picture|movie|film|soundtrack)|soundtrack|ost)\s*.*$"#, ""),
        (#"(?:\s*[\[(])?\s*\b(?:feat\.?|ft\.?|featuring)\s+.*$"#, " "),
        // An Atmos mix is the same song
        (#"[\[(]\s*(?:dolby\s+atmos|dolby|atmos|spatial\s+audio|spatial|360(?:\s*reality\s*audio)?|sony\s+360|mpeg-?\s*h)\s*[\])]|\s*[-–—]\s*(?:dolby\s+atmos|dolby|atmos|spatial\s+audio|spatial)\s*$"#, " "),
        // Bracketed packaging
        (#"[\[(]\s*(?:explicit|clean|(?:official\s+)?(?:music\s+)?(?:audio|video|lyrics?|lyric\s+video|visualizer|hd|4k|mv|full\s+song|full\s+audio|prod\.?\s*(?:by\s*)?[^\])]+)|remaster(?:ed)?(?:\s*\d{2,4})?|\d{2,4}\s*remaster(?:ed)?|deluxe(?:\s*edition)?|bonus(?:\s*track)?|special\s*edition|anniversary(?:\s*edition)?|radio\s*edit|single\s*version|album\s*version|with\s+[^\])]+|from\s+[^\])]+)\s*[\])]"#, " "),
        // The same after a dash
        (#"\s*[-–—|]\s*(?:official\s+)?(?:music\s+)?(?:audio|video|lyrics?|visualizer|mv|full\s+song|coke\s*studio(?:\s*season\s*\d+)?|a\s*colors\s*show|tiny\s*desk|live\s*session|unplugged|acoustic\s*version)\s*$"#, " "),
    ] as [(String, String)]).map { (TextPattern($0.0, ignoringCase: true), $0.1) }
}
