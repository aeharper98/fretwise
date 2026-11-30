import Foundation
import Security

/// The place the app is showing, passed to the widget so the Lock Screen shows the same saying.
/// It lives in a keychain group both the app and the widget can read (keychain-access-groups in
/// PorchTalk.entitlements), which needs no extra setup on Apple's developer site. It's readable
/// after the first unlock, because Lock Screen widgets run while the phone is locked.
enum SharedPlace {
    struct Stored: Codable {
        var place: Place
        var picked: Bool   // chosen with Pick a place, rather than found by location
    }

    /// "TEAMID.com.aeharper98.porchtalk.shared". The team comes from Info.plist (PorchTalkTeam =
    /// $(DEVELOPMENT_TEAM)); without it (a simulator build) there's nothing to share.
    private static var group: String? {
        guard let team = Bundle.main.object(forInfoDictionaryKey: "PorchTalkTeam") as? String,
              !team.isEmpty, !team.hasPrefix("$") else { return nil }
        return "\(team).com.aeharper98.porchtalk.shared"
    }

    private static func query() -> [String: Any]? {
        guard let group else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.aeharper98.porchtalk.place",
                kSecAttrAccount as String: "place",
                kSecAttrAccessGroup as String: group]
    }

    static func save(_ place: Place, picked: Bool) {
        guard var query = query(), let data = try? JSONEncoder().encode(Stored(place: place, picked: picked)) else { return }
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecItemNotFound {
            query.merge(values) { $1 }
            _ = SecItemAdd(query as CFDictionary, nil)
        }
    }

    static func load() -> Stored? {
        guard var query = query() else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }
}
