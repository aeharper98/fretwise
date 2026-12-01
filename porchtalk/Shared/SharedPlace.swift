import Foundation
import Security

/// Small values the app and the widget both read and write. They live in a keychain group both can
/// use (keychain-access-groups in PorchTalk.entitlements), which needs no extra setup on Apple's
/// developer site. They're readable after the first unlock, because Lock Screen widgets run while
/// the phone is locked. Without a team (a simulator build) there's nothing to share: reads give nil.
enum SharedStore {
    /// "TEAMID.com.aeharper98.porchtalk.shared". The team comes from Info.plist (PorchTalkTeam =
    /// $(DEVELOPMENT_TEAM)).
    private static var group: String? {
        guard let team = Bundle.main.object(forInfoDictionaryKey: "PorchTalkTeam") as? String,
              !team.isEmpty, !team.hasPrefix("$") else { return nil }
        return "\(team).com.aeharper98.porchtalk.shared"
    }

    private static func query(_ account: String) -> [String: Any]? {
        guard let group else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.aeharper98.porchtalk.place",
                kSecAttrAccount as String: account,
                kSecAttrAccessGroup as String: group]
    }

    static func write(_ data: Data, as account: String) {
        guard var query = query(account) else { return }
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecItemNotFound {
            query.merge(values) { $1 }
            _ = SecItemAdd(query as CFDictionary, nil)
        }
    }

    static func read(_ account: String) -> Data? {
        guard var query = query(account) else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}

/// The place the app is showing, passed to the widget so the Lock Screen shows the same saying.
enum SharedPlace {
    struct Stored: Codable {
        var place: Place
        var picked: Bool   // chosen with Pick a place, rather than found by location
    }

    static func save(_ place: Place, picked: Bool) {
        guard let data = try? JSONEncoder().encode(Stored(place: place, picked: picked)) else { return }
        SharedStore.write(data, as: "place")
    }

    static func load() -> Stored? {
        SharedStore.read("place").flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
    }
}

/// Which saying each day brought, kept where the app and the widget both see it, so they show the
/// same one and nothing comes back until everything for where you are has been shown.
struct DailyLog: Codable, Equatable {
    var day = 0                          // the day `current` and `here` are for
    var current: [String: String] = [:]  // mix → the saying showing today
    var here: [String: String] = [:]     // place → the saying picked there today
    var seen: [String] = []              // shown on earlier days, oldest first

    static let keep = 800

    static func load() -> DailyLog? {
        SharedStore.read("daily").flatMap { try? JSONDecoder().decode(DailyLog.self, from: $0) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { SharedStore.write(data, as: "daily") }
    }

    /// Moves on to `day`: whatever showed before it counts as seen.
    mutating func roll(to day: Int) {
        guard day > self.day else { return }
        for id in current.values.sorted() + here.values.sorted() { markSeen(id) }
        current = [:]
        here = [:]
        self.day = day
    }

    mutating func markSeen(_ id: String) {
        seen.removeAll { $0 == id }
        seen.append(id)
        if seen.count > Self.keep { seen.removeFirst(seen.count - Self.keep) }
    }
}
