import Foundation

/// One saying, or one regional word ("kind": "word"), and what it means. Loaded from sayings.json,
/// which tools/build.py makes from data/.
struct Saying: Codable, Identifiable, Hashable {
    let id: String
    let text: String
    let means: String
    let regions: [String]
    var kind: String?
    var whereSaid: String?
    var origin: String?
    var example: String?
    var say: String?       // how to say it, when the spelling doesn't tell you
    var literal: String?   // word for word, for sayings in another language

    enum CodingKeys: String, CodingKey {
        case id, text, means, regions, kind, origin, example, say, literal
        case whereSaid = "where"
    }

    var isWord: Bool { kind == "word" }

    /// Sayings go in quotes; words stand on their own.
    var display: String { isWord ? text : "“\(text)”" }
}

/// What the widget shows: sayings and words mixed, or just one of them.
enum Mix: String {
    case both, sayings, words
}

/// A place whose sayings travel together, like Appalachia or New York City.
struct Region: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let country: String    // ISO code; "" for anywhere
    let blurb: String
    var lang: String?      // voice for reading sayings aloud, like en-GB
}

/// Maps where you are to regions. The first rule that matches wins, so specific rules come first.
struct PlaceRule: Codable {
    var country: String?
    var state: String?
    var cities: [String]?
    var minLat: Double?
    var maxLat: Double?
    var minLon: Double?
    var maxLon: Double?
    let regions: [String]
}

struct Library: Codable {
    let regions: [Region]
    let places: [PlaceRule]
    let sayings: [Saying]

    static let shared: Library = {
        guard let url = Bundle.main.url(forResource: "sayings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let library = try? JSONDecoder().decode(Library.self, from: data) else {
            return Library(regions: [], places: [], sayings: [])
        }
        return library
    }()

    func region(_ id: String) -> Region? { regions.first { $0.id == id } }
    func saying(_ id: String) -> Saying? { sayings.first { $0.id == id } }
    func sayings(in region: String) -> [Saying] { sayings.filter { $0.regions.contains(region) } }

    /// The voice to read a saying in: its first region's language, or American English.
    func voice(for saying: Saying) -> String {
        for id in saying.regions { if let lang = region(id)?.lang { return lang } }
        return "en-US"
    }
}

/// Where the person is, as far as the sayings care: a name to show and the regions that fit,
/// most local first. No regions means "anywhere": every saying is fair game.
struct Place: Codable, Equatable {
    var name: String
    var regions: [String]
    var latitude: Double?
    var longitude: Double?

    static let anywhere = Place(name: "Anywhere", regions: [])

    init(name: String, regions: [String], latitude: Double? = nil, longitude: Double? = nil) {
        self.name = name
        self.regions = regions
        self.latitude = latitude
        self.longitude = longitude
    }

    /// "Appalachia · The South"
    var regionNames: String {
        regions.compactMap { Library.shared.region($0)?.name }.joined(separator: " · ")
    }

    /// The label under a saying: the most local region, or the place name.
    var shortLabel: String {
        if let first = regions.first, let region = Library.shared.region(first) { return region.name }
        return name
    }
}

enum SayingPicker {
    /// Sayings that fit a place, most local first; anywhere gets all of them.
    static func pool(for place: Place) -> [Saying] {
        let library = Library.shared
        var seen = Set<String>()
        var out: [Saying] = []
        for id in place.regions {
            for saying in library.sayings(in: id) where seen.insert(saying.id).inserted { out.append(saying) }
        }
        return out.isEmpty ? library.sayings : out
    }

    /// Today's saying (or word) for a place: one a day, the same in the app and on the widget.
    /// It stays all day unless you go somewhere it isn't said; then that place gets its own (and
    /// coming back the same day brings back the one you had). A new day never brings back one
    /// already shown, from any place, until everything for where you are has been shown; then the
    /// one shown longest ago comes first. The choices live in `DailyLog`, shared by the app and the
    /// widget. `record: false` looks ahead without writing anything (the widget's midnight entry).
    static func saying(for place: Place, on date: Date, mix: Mix = .both, record: Bool = true) -> Saying? {
        let order = order(for: place, mix: mix)
        guard !order.isEmpty else { return nil }
        let day = dayNumber(date)
        let stored = DailyLog.load() ?? DailyLog()
        var log = stored
        if day < log.day { log = DailyLog(day: day, seen: log.seen) }   // asked about a day already past
        log.roll(to: day)
        let saying = pick(from: order, key: place.regions.joined(separator: ","), mix: mix, day: day, log: &log)
        if record && day >= stored.day && log != stored { log.save() }
        return saying
    }

    static func dayNumber(_ date: Date) -> Int {
        Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    /// The choice itself, given what's been shown (see `saying(for:on:mix:record:)`).
    static func pick(from order: [Saying], key: String, mix: Mix, day: Int, log: inout DailyLog) -> Saying {
        func inOrder(_ id: String?) -> Saying? { id.flatMap { id in order.first { $0.id == id } } }
        if let kept = inOrder(log.current[mix.rawValue]) { return kept }
        if let back = inOrder(log.here[key]) {
            log.current[mix.rawValue] = back.id
            return back
        }
        let today = Set(log.current.values).union(log.here.values)
        var when: [String: Int] = [:]
        for (i, id) in log.seen.enumerated() { when[id] = i }
        let start = day % order.count
        let turn = Array(order[start...] + order[..<start])
        let choice = turn.first { when[$0.id] == nil && !today.contains($0.id) }
            ?? turn.filter { !today.contains($0.id) }.min { when[$0.id, default: -1] < when[$1.id, default: -1] }
            ?? turn[0]
        log.here[key] = choice.id
        log.current[mix.rawValue] = choice.id
        return choice
    }

    static func order(for place: Place, mix: Mix) -> [Saying] {
        let all = pool(for: place)
        var rng = SeededRandom(seed: stableHash(place.regions.joined(separator: ",") + "|" + mix.rawValue))
        let sayings = localFirst(all.filter { !$0.isWord }, place: place, rng: &rng)
        let words = localFirst(all.filter { $0.isWord }, place: place, rng: &rng)
        switch mix {
        case .sayings: return sayings.isEmpty ? words : sayings
        case .words: return words.isEmpty ? sayings : words
        case .both: return interleave(sayings, words, every: 2)
        }
    }

    /// Shuffled, with two from the place's most local region for each one from its wider regions.
    private static func localFirst(_ items: [Saying], place: Place, rng: inout SeededRandom) -> [Saying] {
        guard place.regions.count > 1, let first = place.regions.first else { return items.shuffled(using: &rng) }
        let local = items.filter { $0.regions.contains(first) }.shuffled(using: &rng)
        let rest = items.filter { !$0.regions.contains(first) }.shuffled(using: &rng)
        return interleave(local, rest, every: 2)
    }

    /// `every` items from `a`, then one from `b`, until both run out.
    private static func interleave(_ a: [Saying], _ b: [Saying], every: Int) -> [Saying] {
        var out: [Saying] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            for _ in 0..<every where i < a.count {
                out.append(a[i])
                i += 1
            }
            if j < b.count {
                out.append(b[j])
                j += 1
            }
        }
        return out
    }

    static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in s.utf8 { h ^= UInt64(byte); h = h &* 0x0000_0100_0000_01B3 }
        return h
    }
}

/// xorshift: the same seed gives the same order on every launch and in the widget.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x2545_F491_4F6C_DD1D : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
