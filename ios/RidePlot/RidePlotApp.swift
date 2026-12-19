import SwiftUI

@main
struct RidePlotApp: App {
    @StateObject private var store = RouteStore.shared
    @StateObject private var engine = LocationRideEngine.shared
    @StateObject private var ble = BLESensorHub.shared
    @StateObject private var healthKit = HealthKitSyncService.shared
    @StateObject private var strava = StravaSyncService.shared
    @AppStorage("rideplot_hide_quickstart") private var hideQuickStart: Bool = false
    @State private var selectedTab: Int = 0
    @State private var showQuickStart: Bool = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                TabView(selection: $selectedTab) {
                    PlannerView(selectedTab: $selectedTab, showQuickStart: $showQuickStart)
                        .tabItem {
                            Label("Plan", systemImage: "map.fill")
                        }
                        .tag(0)

                    RideCockpitView()
                        .tabItem {
                            Label("Ride", systemImage: "bicycle")
                        }
                        .tag(1)

                    LibraryView(selectedTab: $selectedTab)
                        .tabItem {
                            Label("Library", systemImage: "folder.fill")
                        }
                        .tag(2)

                    SettingsView(showQuickStart: $showQuickStart)
                        .tabItem {
                            Label("Settings", systemImage: "gearshape.fill")
                        }
                        .tag(3)
                }

                if showQuickStart {
                    QuickStartGuideCard(isPresented: $showQuickStart)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(99)
                }
            }
            .environmentObject(store)
            .environmentObject(engine)
            .environmentObject(ble)
            .environmentObject(healthKit)
            .environmentObject(strava)
            .preferredColorScheme(.dark)
            .onAppear {
                engine.requestPermission()
                if !hideQuickStart {
                    showQuickStart = true
                }
            }
        }
    }
}
