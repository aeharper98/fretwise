import SwiftUI

@main
struct PorchTalkApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { model.open($0) }
                .onChange(of: phase) { _, phase in if phase == .active { model.becameActive() } }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    model.refreshToday()
                }
                .tint(Theme.amber)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack { HereView() }
                .tabItem { Label("Here", systemImage: "location.fill") }
                .tag(AppTab.here)
            NavigationStack { ExploreView() }
                .tabItem { Label("Explore", systemImage: "map") }
                .tag(AppTab.explore)
            NavigationStack { SavedView() }
                .tabItem { Label("Saved", systemImage: "heart") }
                .tag(AppTab.saved)
        }
        .sheet(item: $model.opened) { saying in
            NavigationStack {
                SayingDetailView(saying: saying)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { model.opened = nil } }
                    }
            }
        }
        .sheet(isPresented: $model.showWidgetHelp) { WidgetHelpView() }
        .sheet(item: $model.suggesting) { SuggestView(suggestion: $0) }
        .sheet(item: $model.shotRegion) { region in
            NavigationStack {
                RegionView(region: region)
                    .navigationDestination(for: Saying.self) { SayingDetailView(saying: $0) }
            }
        }
        .fullScreenCover(item: $model.shotLock) { saying in
            LockScreenMock(saying: saying, label: SayingTile.label(for: saying, at: model.place))
        }
    }
}
