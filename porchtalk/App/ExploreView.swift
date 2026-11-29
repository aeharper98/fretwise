import SwiftUI

/// Browse every region's sayings.
struct ExploreView: View {
    var body: some View {
        List {
            ForEach(RegionGroups.all, id: \.title) { shelf in
                Section(shelf.title) {
                    ForEach(shelf.regions) { region in
                        NavigationLink(value: region) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(region.name)
                                    .font(.system(.body, design: .serif).weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                Text("\(Library.shared.sayings(in: region.id).count) sayings")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .navigationTitle("Explore")
        .navigationDestination(for: Region.self) { RegionView(region: $0) }
        .navigationDestination(for: Saying.self) { SayingDetailView(saying: $0) }
    }
}

struct RegionView: View {
    let region: Region

    var body: some View {
        List {
            Section {
                Text(region.blurb)
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(Library.shared.sayings(in: region.id)) { saying in
                    NavigationLink(value: saying) { SayingRow(saying: saying) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.paper)
        .navigationTitle(region.name)
    }
}

struct SavedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.saved.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "heart")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.amber)
                    Text("Sayings you save show up here.")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Tap the heart on any saying.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.saved.compactMap { Library.shared.saying($0) }) { saying in
                        NavigationLink(value: saying) { SayingRow(saying: saying) }
                    }
                    .onDelete { offsets in model.saved.remove(atOffsets: offsets) }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.paper)
        .navigationTitle("Saved")
        .navigationDestination(for: Saying.self) { SayingDetailView(saying: $0) }
    }
}

/// Everything about one saying: what it means, where you'll hear it, where it comes from, how to use it.
struct SayingDetailView: View {
    @EnvironmentObject private var model: AppModel
    let saying: Saying

    private var regions: [Region] { saying.regions.compactMap { Library.shared.region($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("“\(saying.text)”")
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let say = saying.say {
                        Label("Say it “\(say)”", systemImage: "mouth")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                    if let literal = saying.literal {
                        Text("Word for word: \(literal)")
                            .font(.subheadline.italic())
                            .foregroundStyle(Theme.muted)
                    }
                    HStack(spacing: 10) {
                        Button { Speaker.shared.say(saying) } label: { Label("Hear it", systemImage: "speaker.wave.2.fill") }
                        Button { model.toggleSaved(saying) } label: {
                            Label(model.isSaved(saying) ? "Saved" : "Save", systemImage: model.isSaved(saying) ? "heart.fill" : "heart")
                        }
                        ShareLink(item: shareText) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
                }

                part("What it means", saying.means)
                part("Where you'll hear it", saying.whereSaid ?? regions.map(\.blurb).first ?? "")
                if let origin = saying.origin { part("Where it comes from", origin) }
                if let example = saying.example {
                    VStack(alignment: .leading, spacing: 6) {
                        heading("Use it")
                        Text(example)
                            .font(.system(.body, design: .serif).italic())
                            .foregroundStyle(Theme.ink)
                    }
                }
                if !regions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        heading("Heard in")
                        ForEach(regions) { region in
                            NavigationLink(value: region) {
                                Label(region.name, systemImage: "mappin.and.ellipse")
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.paper)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Region.self) { RegionView(region: $0) }
    }

    private var shareText: String {
        "“\(saying.text)” — \(saying.means)"
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.amber)
    }

    @ViewBuilder private func part(_ title: String, _ content: String) -> some View {
        if !content.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                heading(title)
                Text(content)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
