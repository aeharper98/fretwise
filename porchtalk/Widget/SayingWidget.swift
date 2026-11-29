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
        return SayingEntry(date: .now, saying: SayingPicker.saying(for: place, at: .now), place: place, needsLocation: missing)
    }

    func timeline(for configuration: PlaceIntent, in context: Context) async -> Timeline<SayingEntry> {
        let (place, missing) = await resolve(configuration, wait: 5)
        let now = Date()
        let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        // a new saying each hour; after three hours the widget asks again, which also notices if you've moved
        let entries = (0..<4).map { i -> SayingEntry in
            let date = i == 0 ? now : hour.addingTimeInterval(Double(i) * 3600)
            return SayingEntry(date: date, saying: SayingPicker.saying(for: place, at: date), place: place, needsLocation: missing)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    /// The place to draw from, and whether it's only a stand-in because location isn't available yet.
    private func resolve(_ configuration: PlaceIntent, wait: TimeInterval) async -> (Place, Bool) {
        if configuration.place != .here, let region = Library.shared.region(configuration.place.rawValue) {
            return (Place(name: region.name, regions: [region.id]), false)
        }
        if let location = await WidgetLocator.shared.location(timeout: wait) {
            if PlaceCache.fits(PlaceCache.last, location), let cached = PlaceCache.last { return (cached, false) }
            if let found = await PlaceFinder.place(for: location, timeout: wait + 1) {
                PlaceCache.last = found
                return (found, false)
            }
        }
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

    private var text: String {
        entry.saying?.text ?? "Open Porch Talk to hear what folks say around here."
    }
    /// The region this saying comes from: the most local of the place's regions that says it,
    /// or the saying's own region when the place has none.
    private var label: String {
        if entry.needsLocation { return "Open Porch Talk" }
        guard let saying = entry.saying else { return entry.place.shortLabel }
        let id = entry.place.regions.first(where: { saying.regions.contains($0) }) ?? saying.regions.first
        return id.flatMap { Library.shared.region($0)?.name } ?? entry.place.shortLabel
    }
    private var link: URL {
        if let saying = entry.saying, !entry.needsLocation { return URL(string: "porchtalk://saying/\(saying.id)")! }
        return URL(string: "porchtalk://here")!
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text("“\(text)”")
            case .accessoryRectangular:
                rectangular
            case .systemMedium:
                card(size: 22, lines: 4)
            default:
                card(size: 17, lines: 5)
            }
        }
        .widgetURL(link)
        .containerBackground(for: .widget) {
            if family == .systemSmall || family == .systemMedium { Theme.paper } else { Color.clear }
        }
    }

    /// Lock screen: the saying in up to three lines, the place underneath.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .opacity(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Home screen: the saying set like a quote on warm paper.
    private func card(size: CGFloat, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("“")
                .font(.system(size: 34, weight: .bold, design: .serif))
                .foregroundStyle(Theme.amber)
                .frame(height: 18, alignment: .top)
            Text(text)
                .font(.system(size: size, weight: .semibold, design: .serif))
                .foregroundStyle(Theme.ink)
                .lineLimit(lines)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.amber)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
