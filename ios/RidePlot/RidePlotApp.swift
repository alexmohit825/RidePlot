import SwiftUI

@main
struct RidePlotApp: App {
    @StateObject private var store = RouteStore.shared
    @StateObject private var engine = LocationRideEngine.shared
    @StateObject private var ble = BLESensorHub.shared
    @StateObject private var healthKit = HealthKitSyncService.shared
    @StateObject private var strava = StravaSyncService.shared
    @State private var selectedTab: Int = 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                PlannerView(selectedTab: $selectedTab)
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

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                    .tag(3)
            }
            .environmentObject(store)
            .environmentObject(engine)
            .environmentObject(ble)
            .environmentObject(healthKit)
            .environmentObject(strava)
            .preferredColorScheme(.dark)
            .onAppear {
                engine.requestPermission()
            }
        }
    }
}
