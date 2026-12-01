import SwiftUI
import CoreLocation
import WidgetKit
import AVFoundation

/// The app's state: where you are (or the place you picked), your saved sayings, and a saying to
/// open when the widget is tapped.
@MainActor
final class AppModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status { case unknown, finding, found, denied, failed }

    @Published var place: Place
    @Published var status: Status = .unknown
    @Published var pickedRegion: String? {
        didSet { UserDefaults.standard.set(pickedRegion, forKey: "pickedRegion"); refreshPlace() }
    }
    @Published var saved: [String] {
        didSet { UserDefaults.standard.set(saved, forKey: "saved") }
    }
    @Published var opened: Saying?
    /// Today's saying for where you are: the same one the Lock Screen widget shows.
    @Published private(set) var today: Saying?
    @Published var showWidgetHelp = false
    @Published var tab: AppTab = .here
    @Published var suggesting: Suggestion?

    /// Opens the suggestion form, filled in with where you are (and the saying, for a fix).
    func suggest(_ kind: Suggestion.Kind, about saying: Saying? = nil) {
        var s = Suggestion(kind: kind)
        s.whereSaid = place.regions.isEmpty ? "" : place.name
        if let saying {
            s.text = saying.text
            s.whereSaid = saying.regions.compactMap { Library.shared.region($0)?.name }.joined(separator: ", ")
        }
        suggesting = s
    }

    // Screenshot mode, from launch arguments (see porchtalk/tools/screenshots.sh): a fixed place,
    // a fixed saying for the day, and a screen to open, so App Store screenshots come out the same.
    @Published var shotLock: Saying?
    @Published var shotRegion: Region?
    private(set) var pinnedNow: Saying?
    private var shotPlace: Place?

    private let manager = CLLocationManager()
    private var found: Place?

    override init() {
        found = PlaceCache.last
        pickedRegion = UserDefaults.standard.string(forKey: "pickedRegion")
        saved = UserDefaults.standard.stringArray(forKey: "saved") ?? []
        place = PlaceCache.last ?? .anywhere
        super.init()
        readScreenshotArguments()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        refreshPlace()
        if found != nil || shotPlace != nil { status = .found }
    }

    private func readScreenshotArguments() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let spec = value("-place") {   // "Knoxville, Tennessee|appalachia,south"
            let parts = spec.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 { shotPlace = Place(name: parts[0], regions: parts[1].split(separator: ",").map(String.init)) }
        }
        let library = Library.shared
        pinnedNow = value("-now").flatMap { library.saying($0) }
        opened = value("-open").flatMap { library.saying($0) }
        shotLock = value("-lock").flatMap { library.saying($0) }
        shotRegion = value("-region").flatMap { library.region($0) }
        if let tab = value("-tab").flatMap(AppTab.init(rawValue:)) { self.tab = tab }
        if let saved = value("-saved") { self.saved = saved.split(separator: ",").map(String.init) }
    }

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    /// Asks for location the first time; afterwards just looks again.
    func locate() {
        if shotPlace != nil { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = .finding
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .denied
        default:
            status = .finding
            manager.requestLocation()
        }
    }

    private func refreshPlace() {
        if let shotPlace {
            place = shotPlace
            refreshToday()
            return
        }
        let before = place
        if let id = pickedRegion, let region = Library.shared.region(id) {
            place = Place(name: region.name, regions: [region.id])
        } else {
            place = found ?? .anywhere
        }
        // the widget reads this to show the same saying as the app
        if pickedRegion != nil || found != nil {
            SharedPlace.save(place, picked: pickedRegion != nil)
        }
        if place != before { WidgetCenter.shared.reloadAllTimelines() }
        refreshToday()
    }

    /// Works out today's saying (also at midnight and whenever the app comes back). When that
    /// picks a new one, the widget is told to catch up so the two keep showing the same saying.
    func refreshToday() {
        if let pinnedNow {
            today = pinnedNow
            return
        }
        let before = DailyLog.load()
        today = SayingPicker.saying(for: place, on: .now)
        if DailyLog.load() != before { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// Back in the app: a new day may have started, and you may have moved since it last looked.
    func becameActive() {
        refreshToday()
        if shotPlace == nil, pickedRegion == nil,
           [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) {
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if self.shotPlace != nil { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.status = .finding
                self.manager.requestLocation()
            case .denied, .restricted:
                self.status = .denied
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            if let place = await PlaceFinder.place(for: location) {
                self.found = place
                PlaceCache.last = place
                self.status = .found
                self.refreshPlace()
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                self.status = self.found == nil ? .failed : .found
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.status = self.found == nil ? .failed : .found }
    }

    // MARK: saved sayings

    func isSaved(_ saying: Saying) -> Bool { saved.contains(saying.id) }

    func toggleSaved(_ saying: Saying) {
        if let i = saved.firstIndex(of: saying.id) { saved.remove(at: i) } else { saved.insert(saying.id, at: 0) }
    }

    // MARK: links from the widget: porchtalk://saying/<id> or porchtalk://here

    func open(_ url: URL) {
        guard url.scheme == "porchtalk" else { return }
        if url.host == "saying", let id = url.pathComponents.dropFirst().first, let saying = Library.shared.saying(id) {
            opened = saying
        } else {
            opened = nil
            if found == nil { locate() }
        }
    }
}

enum AppTab: String { case here, explore, saved }

/// Reads sayings aloud in the voice of their region, through the speaker even with the ringer off.
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    func say(_ saying: Saying) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: saying.text)
        let lang = Library.shared.voice(for: saying)
        utterance.voice = AVSpeechSynthesisVoice(language: lang) ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.45
        synth.speak(utterance)
    }
}
