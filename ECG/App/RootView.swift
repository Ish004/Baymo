import SwiftUI

struct RootView: View {
    @Environment(DemoStore.self) private var store

    var body: some View {
        Group {
            if store.storageProblem == .couldNotOpen {
                StorageRecoveryView()
            } else if store.showsDataDeleted {
                DataDeletedView()
            } else if store.hasCompletedSetup {
                MainTabView()
            } else {
                SetupFlowView()
            }
        }
        .animation(.default, value: store.hasCompletedSetup)
        .onChange(of: store.preferences.darkMode == true, initial: true) { _, dark in
            // On the window, so screens already presented over it switch too.
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows { window.overrideUserInterfaceStyle = dark ? .dark : .light }
            }
        }
        .safeAreaInset(edge: .top) {
            if store.storageProblem == .couldNotSave { StorageProblemBanner().padding(.horizontal) }
        }
        #if DEBUG
        .resultPreviewOnLaunch()
        .showsTouchesOnRequest()
        #endif
    }
}

/// Each destination retains its navigation stack; urgent help uses the native trailing position.
enum AppTab: Hashable { case home, history, emergency }

struct MainTabView: View {
    @State private var tab = AppTab.home
    @State private var showProfile = false
    @State private var previousTab = AppTab.home

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "heart.fill", value: AppTab.home) {
                HomeView(tab: $tab, showProfile: $showProfile)
            }
            .accessibilityIdentifier("tab.today")
            Tab("History", systemImage: "book.fill", value: AppTab.history) {
                NavigationStack {
                    HistoryCalendarView(audience: .parent)
                        .navigationTitle("History")
                        .navigationBarTitleDisplayMode(.large)
                }
            }
            .accessibilityIdentifier("tab.history")
            Tab(value: AppTab.emergency, role: .prominent) {
                EmergencyView(onClose: { tab = previousTab })
                    .toolbar(.hidden, for: .tabBar)
            } label: {
                Label {
                    Text("Get Help")
                } icon: {
                    if let symbol = UIImage(systemName: "cross.case.fill") {
                        Image(uiImage: symbol.withTintColor(.systemRed, renderingMode: .alwaysOriginal))
                    }
                }
            }
            .accessibilityIdentifier("toolbar.emergency")
        }
        .tabBarMinimizeBehavior(.never)
        .onChange(of: tab) { oldTab, newTab in
            if newTab == .emergency { previousTab = oldTab }
        }
        .environment(\.returnHome, ReturnHomeAction {
            showProfile = false
            tab = .home
        })
    }

}

#Preview {
    RootView()
        .environment(DemoStore())
}
