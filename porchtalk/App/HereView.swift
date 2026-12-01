import SwiftUI
import WidgetKit

/// The first tab: where you are, the saying on your lock screen right now, and more from around here.
struct HereView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picking = false

    private var now: Saying? { model.today }
    private var more: [Saying] { SayingPicker.pool(for: model.place).filter { $0.id != now?.id && !$0.isWord } }
    private var words: [Saying] { SayingPicker.pool(for: model.place).filter { $0.id != now?.id && $0.isWord } }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            if let now {
                Section {
                    NavigationLink(value: now) { QuoteCard(saying: now) }
                } header: {
                    Text("Today's saying")
                } footer: {
                    Text("The same one is on your Lock Screen widget. A new one comes every day, and none comes back until you've seen every one from here. Go somewhere this one isn't said and you'll get one from there.")
                }
            }
            Section {
                Button {
                    model.showWidgetHelp = true
                } label: {
                    Label("Put Porch Talk on your Lock Screen", systemImage: "lock.iphone")
                }
                Button {
                    model.suggest(.saying)
                } label: {
                    Label("Suggest a saying or word from here", systemImage: "plus.bubble")
                }
            }
            Section(model.place.regions.isEmpty ? "Sayings from all over" : "Sayings from around here") {
                ForEach(more) { saying in
                    NavigationLink(value: saying) { SayingRow(saying: saying) }
                }
            }
            if !words.isEmpty {
                Section(model.place.regions.isEmpty ? "Words from all over" : "Words from around here") {
                    ForEach(words) { word in
                        NavigationLink(value: word) { SayingRow(saying: word) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .navigationTitle("Porch Talk")
        .navigationDestination(for: Saying.self) { SayingDetailView(saying: $0) }
        .sheet(isPresented: $picking) { PlacePicker() }
        .onAppear { if model.status == .unknown && model.pickedRegion == nil { model.locate() } }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.pickedRegion == nil ? "You're in" : "Sayings from")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.muted)
            Text(model.place.name)
                .font(.system(.largeTitle, design: .serif).weight(.bold))
                .foregroundStyle(Theme.ink)
            if !model.place.regionNames.isEmpty && model.place.regionNames != model.place.name {
                Text(model.place.regionNames)
                    .font(.headline)
                    .foregroundStyle(Theme.amber)
            }
            statusLine
            HStack(spacing: 10) {
                if model.pickedRegion != nil {
                    Button("Use where I am") { model.pickedRegion = nil; model.locate() }
                } else {
                    Button { model.locate() } label: { Label("Find me", systemImage: "location") }
                }
                Button("Pick a place") { picking = true }
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch model.status {
        case .finding:
            Label("Finding where you are…", systemImage: "location.circle").font(.footnote).foregroundStyle(Theme.muted)
        case .denied:
            Text("Location is off for Porch Talk. Turn it on in Settings (While Using the App or Widgets), or pick a place.")
                .font(.footnote).foregroundStyle(Theme.muted)
        case .failed:
            Text("Couldn't work out where you are just now. Showing sayings from all over.")
                .font(.footnote).foregroundStyle(Theme.muted)
        default:
            if model.place.regions.isEmpty && model.status == .found {
                Text("We don't have sayings from here yet, so here are favourites from all over.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// A saying set large, like the widget.
struct QuoteCard: View {
    let saying: Saying

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if saying.isWord {
                Text("WORD")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Theme.amber)
            }
            Text(saying.display)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(saying.means)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
        }
        .padding(.vertical, 8)
    }
}

struct SayingRow: View {
    let saying: Saying

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(saying.text)
                .font(.system(.body, design: .serif).weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(saying.means)
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}

/// Choose a region by hand, for when location is off or you want sayings from somewhere else.
struct PlacePicker: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { model.pickedRegion = nil; model.locate(); dismiss() } label: {
                        Label("Where I am", systemImage: "location.fill")
                    }
                }
                ForEach(RegionGroups.all, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.regions) { region in
                            Button { model.pickedRegion = region.id; dismiss() } label: {
                                HStack {
                                    Text(region.name).foregroundStyle(Theme.ink)
                                    Spacer()
                                    if model.pickedRegion == region.id { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Pick a place")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Regions grouped by country for lists: the US first, then the rest of the English-speaking world, then others.
enum RegionGroups {
    struct Shelf { let title: String; let regions: [Region] }

    static let all: [Shelf] = {
        let regions = Library.shared.regions.filter { !$0.country.isEmpty }
        let titles: [(String, Set<String>)] = [
            ("United States", ["US"]),
            ("Britain and Ireland", ["GB", "IE"]),
            ("Canada, Australia and New Zealand", ["CA", "AU", "NZ"])
        ]
        var used = Set<String>()
        var out: [Shelf] = []
        for (title, countries) in titles {
            let list = regions.filter { countries.contains($0.country) }
            used.formUnion(list.map(\.id))
            if !list.isEmpty { out.append(Shelf(title: title, regions: list)) }
        }
        let rest = regions.filter { !used.contains($0.id) }
        if !rest.isEmpty { out.append(Shelf(title: "Around the world", regions: rest)) }
        return out
    }()
}

struct WidgetHelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    step(1, "Lock your iPhone, then touch and hold the Lock Screen until it zooms out.")
                    step(2, "Tap Customize, then choose the Lock Screen.")
                    step(3, "Tap the widget area under the clock and choose Porch Talk. The wide one shows the whole saying.")
                    step(4, "On iOS 26 you can drag the widget row down to the bottom of the screen, just above the flashlight and camera.")
                    step(5, "Tap Done. A new saying shows up every day, and it never repeats until you've seen them all. Tap it to read what it means.")
                } header: {
                    Text("Lock Screen")
                }
                Section {
                    step(1, "Touch and hold the Porch Talk widget on your Lock Screen or Home Screen, then tap Edit Widget.")
                    step(2, "Leave Place on Same as the app, or pick a region to get its sayings wherever you are.")
                } header: {
                    Text("Sayings from somewhere else")
                }
                Section {
                    Text("The widget needs location set to While Using the App or Widgets. You can change that in Settings › Privacy & Security › Location Services › Porch Talk.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            .navigationTitle("Add the widget")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.headline)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Theme.amber.opacity(0.18)))
                .foregroundStyle(Theme.amber)
            Text(text)
        }
        .padding(.vertical, 2)
    }
}
