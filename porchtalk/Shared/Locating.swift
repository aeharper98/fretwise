import Foundation
import CoreLocation

/// Turns a location into a Place: reverse geocodes it, then matches the country, state and town
/// against the place rules in sayings.json. Shared by the app and the widget.
enum PlaceFinder {
    static func place(for location: CLLocation, timeout: TimeInterval = 8) async -> Place? {
        guard let mark = await placemark(for: location, timeout: timeout) else { return nil }
        return place(from: mark, at: location)
    }

    static func place(from mark: CLPlacemark, at location: CLLocation) -> Place {
        let country = (mark.isoCountryCode ?? "").uppercased()
        var state = mark.administrativeArea ?? ""
        if country == "US", let code = usStates[state] { state = code }
        if country == "CA", let code = caProvinces[state] { state = code }
        let city = mark.locality ?? mark.subAdministrativeArea ?? ""
        let regions = match(country: country, state: state, city: city,
                            lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        let area: String
        switch country {
        case "US": area = usStateNames[state] ?? state
        case "GB", "CA", "AU": area = mark.administrativeArea ?? mark.country ?? ""
        default: area = mark.country ?? ""
        }
        let name = [city, area].filter { !$0.isEmpty }.joined(separator: ", ")
        return Place(name: name.isEmpty ? "Here" : name, regions: regions,
                     latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    static func match(country: String, state: String, city: String, lat: Double, lon: Double) -> [String] {
        for rule in Library.shared.places {
            if let c = rule.country, c != country { continue }
            if let s = rule.state, s.caseInsensitiveCompare(state) != .orderedSame { continue }
            if let cities = rule.cities, !cities.contains(where: { $0.caseInsensitiveCompare(city) == .orderedSame }) { continue }
            if let v = rule.minLat, lat < v { continue }
            if let v = rule.maxLat, lat > v { continue }
            if let v = rule.minLon, lon < v { continue }
            if let v = rule.maxLon, lon > v { continue }
            return rule.regions
        }
        return []
    }

    /// Reverse geocoding needs the network; give up after `timeout` seconds rather than hang a widget.
    private static func placemark(for location: CLLocation, timeout: TimeInterval) async -> CLPlacemark? {
        await withTaskGroup(of: CLPlacemark?.self) { group in
            group.addTask {
                let marks = try? await CLGeocoder().reverseGeocodeLocation(location)
                return marks?.first
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    static let usStateNames: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
        "CT": "Connecticut", "DE": "Delaware", "DC": "Washington, D.C.", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii",
        "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana",
        "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi",
        "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey",
        "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma",
        "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota",
        "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington",
        "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming", "PR": "Puerto Rico"
    ]
    static let usStates: [String: String] = {
        var out: [String: String] = [:]
        for (code, name) in usStateNames { out[name] = code }
        out["District of Columbia"] = "DC"
        return out
    }()
    static let caProvinces: [String: String] = [
        "Alberta": "AB", "British Columbia": "BC", "Manitoba": "MB", "New Brunswick": "NB",
        "Newfoundland and Labrador": "NL", "Nova Scotia": "NS", "Ontario": "ON", "Prince Edward Island": "PE",
        "Quebec": "QC", "Québec": "QC", "Saskatchewan": "SK", "Northwest Territories": "NT", "Nunavut": "NU", "Yukon": "YT"
    ]
}

/// The last place found, kept so a widget can show something when location or the network is slow.
enum PlaceCache {
    private static let key = "lastPlace"

    static var last: Place? {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(Place.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    /// The cached place still fits if it was found within about 25 km of here.
    static func fits(_ place: Place?, _ location: CLLocation) -> Bool {
        guard let place, let lat = place.latitude, let lon = place.longitude else { return false }
        return CLLocation(latitude: lat, longitude: lon).distance(from: location) < 25_000
    }
}
