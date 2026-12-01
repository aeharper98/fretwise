import WidgetKit
import SwiftUI
import AppIntents
import CoreLocation

@main
struct PorchTalkWidgets: WidgetBundle {
    var body: some Widget {
        SayingWidget()
    }
}

struct SayingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PorchTalkSaying", intent: PlaceIntent.self, provider: SayingProvider()) { entry in
            SayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Local saying")
        .description("A saying folks say where you are. Tap it to learn what it means.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .systemSmall, .systemMedium])
    }
}

/// The widget's settings (touch and hold, Edit Widget): where the sayings come from.
struct PlaceIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Sayings from" }
    static var description: IntentDescription { "Show sayings from where you are, or from a place you pick." }

    @Parameter(title: "Place", default: .here)
    var place: PlaceChoice

    @Parameter(title: "Show", default: .both)
    var show: ShowChoice
}

enum ShowChoice: String, AppEnum {
    case both, sayings, words

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Show" }

    static var caseDisplayRepresentations: [ShowChoice: DisplayRepresentation] {
        [.both: "Sayings and words", .sayings: "Sayings only", .words: "Words only"]
    }

    var mix: Mix { Mix(rawValue: rawValue) ?? .both }
}

struct SayingEntry: TimelineEntry {
    let date: Date
    let saying: Saying?
    let place: Place
    let needsLocation: Bool   // "Where I am" with no location yet: the widget says to open the app
}

struct SayingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SayingEntry {
        let place = Place(name: "Appalachia", regions: ["appalachia"])
        return SayingEntry(date: .now, saying: Library.shared.saying("creek-dont-rise") ?? Library.shared.sayings.first,
                           place: place, needsLocation: false)
    }

    func snapshot(for configuration: PlaceIntent, in context: Context) async -> SayingEntry {
        if context.isPreview { return placeholder(in: context) }
        let (place, missing) = await resolve(configuration, wait: 2)
        let saying = SayingPicker.saying(for: place, on: .now, mix: configuration.show.mix)
        return SayingEntry(date: .now, saying: saying, place: place, needsLocation: missing)
    }

    func timeline(for configuration: PlaceIntent, in context: Context) async -> Timeline<SayingEntry> {
        let (place, missing) = await resolve(configuration, wait: 5)
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        // today's saying now and tomorrow's at midnight (worked out ahead, so nothing is written for
        // it yet); every few hours the widget looks again, which is how it notices that you've moved
        let mix = configuration.show.mix
        let entries = [
            SayingEntry(date: now, saying: SayingPicker.saying(for: place, on: now, mix: mix),
                        place: place, needsLocation: missing),
            SayingEntry(date: midnight, saying: SayingPicker.saying(for: place, on: midnight, mix: mix, record: false),
                        place: place, needsLocation: missing),
        ]
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(3 * 3600)))
    }

    /// The place to draw from, and whether it's only a stand-in because location isn't available yet.
    /// Set to a region: that region. Otherwise the app's place, so the two show the same saying:
    /// a place picked in the app always, and a place found by location while you're still near it.
    /// Away from it (or before the app has run), the widget finds where you are itself.
    private func resolve(_ configuration: PlaceIntent, wait: TimeInterval) async -> (Place, Bool) {
        if configuration.place != .here, let region = Library.shared.region(configuration.place.rawValue) {
            return (Place(name: region.name, regions: [region.id]), false)
        }
        let shared = SharedPlace.load()
        if let shared, shared.picked { return (shared.place, false) }
        if let location = await WidgetLocator.shared.location(timeout: wait) {
            if let app = shared?.place, PlaceCache.fits(app, location) { return (app, false) }
            if PlaceCache.fits(PlaceCache.last, location), let cached = PlaceCache.last { return (cached, false) }
            if let found = await PlaceFinder.place(for: location, timeout: wait + 1) {
                PlaceCache.last = found
                return (found, false)
            }
        }
        if let app = shared?.place { return (app, false) }
        if let cached = PlaceCache.last { return (cached, false) }
        return (.anywhere, true)
    }
}

/// One-shot location for the widget. Core Location calls its delegate on the thread that made the
/// manager, so it lives on the main actor; widgets get location only if the app was allowed it.
@MainActor
final class WidgetLocator: NSObject, CLLocationManagerDelegate {
    static let shared = WidgetLocator()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func location(timeout: TimeInterval) async -> CLLocation? {
        if let recent = manager.location, -recent.timestamp.timeIntervalSinceNow < 20 * 60 { return recent }
        guard manager.isAuthorizedForWidgetUpdates else { return manager.location }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self.finish(self.manager.location)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        let done = waiting
        waiting = []
        for continuation in done { continuation.resume(returning: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}

struct SayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SayingEntry

    private var label: String {
        entry.needsLocation ? "Open Porch Talk" : SayingTile.label(for: entry.saying, at: entry.place)
    }
    private var link: URL {
        if let saying = entry.saying, !entry.needsLocation { return URL(string: "porchtalk://saying/\(saying.id)")! }
        return URL(string: "porchtalk://here")!
    }
    private var style: SayingTile.Style {
        switch family {
        case .accessoryInline: return .inline
        case .accessoryRectangular: return .rectangular
        case .systemMedium: return .medium
        default: return .small
        }
    }

    var body: some View {
        SayingTile(saying: entry.saying, label: label, style: style)
            .widgetURL(link)
            .containerBackground(for: .widget) {
                if family == .systemSmall || family == .systemMedium { Theme.paper } else { Color.clear }
            }
    }
}
