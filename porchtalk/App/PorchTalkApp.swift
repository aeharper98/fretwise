import SwiftUI

@main
struct PorchTalkApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { model.open($0) }
                .tint(Theme.amber)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            NavigationStack { HereView() }
                .tabItem { Label("Here", systemImage: "location.fill") }
            NavigationStack { ExploreView() }
                .tabItem { Label("Explore", systemImage: "map") }
            NavigationStack { SavedView() }
                .tabItem { Label("Saved", systemImage: "heart") }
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
    }
}
