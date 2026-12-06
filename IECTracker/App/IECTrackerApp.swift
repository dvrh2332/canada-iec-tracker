import SwiftUI
import UserNotifications

@main
struct IECTrackerApp: App {
    @State private var tracker = TrackerStore()
    @State private var checklist = ChecklistStore()
    @Environment(\.scenePhase) private var scenePhase
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(tracker)
                .environment(checklist)
                .tint(.maple)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { tracker.scheduleBackgroundRefresh() }
        }
        .backgroundTask(.appRefresh(TrackerStore.backgroundTaskID)) {
            await tracker.backgroundRefresh()
        }
    }
}

/// Shows notifications even while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound, .list] }
}

struct RootView: View {
    @Environment(TrackerStore.self) private var tracker
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("Status", systemImage: "gauge.with.dots.needle.67percent") { DashboardView() }
            Tab("Updates", systemImage: "clock.arrow.circlepath") { UpdatesView() }
            Tab("Checklist", systemImage: "checklist") { ChecklistView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .task {
            if await LocalNotifier.authorizationStatus() == .notDetermined { await LocalNotifier.requestPermission() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await tracker.refresh() } }
        }
    }
}
