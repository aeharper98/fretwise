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

    /// The saying (or word) for the hour that holds `date`. Each day walks the pool in a fresh
    /// shuffled order, so the lock screen changes every hour without repeats. Two of every three
    /// come from the most local region, and with `.both` two sayings go by for every word.
    static func saying(for place: Place, at date: Date, mix: Mix = .both) -> Saying? {
        let order = dayOrder(for: place, at: date, mix: mix)
        guard !order.isEmpty else { return nil }
        let hour = Calendar.current.component(.hour, from: date)
        return order[hour % order.count]
    }

    static func dayOrder(for place: Place, at date: Date, mix: Mix) -> [Saying] {
        let all = pool(for: place)
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        var rng = SeededRandom(seed: UInt64(day) &* 0x9E37_79B9_7F4A_7C15 ^ stableHash(place.regions.joined(separator: ",")))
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
