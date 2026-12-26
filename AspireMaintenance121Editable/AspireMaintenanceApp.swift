import SwiftUI
import UserNotifications

@main
struct AspireMaintenanceApp: App {
    @StateObject private var store = AspireStore()
    @StateObject private var deviceSync = AspireDeviceSyncController()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        G.applyChrome(modern: AspireDesign.isModern)
        // Set before launch ends, so a tapped reminder can open Visits.
        UNUserNotificationCenter.current().delegate = VisitReminders.shared
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(store)
                .environmentObject(deviceSync)
                .onAppear {
                    #if targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("-gardenDemo") {
                        store.loadPreview(GardenPreviewSupport.sample())
                        VisitReminders.shared.attach(store)
                        GardenPreviewSupport.checkReminders(store)
                        return
                    }
                    #endif
                    deviceSync.attach(store)
                    VisitReminders.shared.attach(store)
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { await store.refreshOverdueNotifications() }
                Task { await VisitReminders.shared.refresh() }
                store.performAutomaticCloudBackup(reason: "App opened")
                deviceSync.start()
            } else if phase == .background {
                Task { await VisitReminders.shared.refresh() }
                store.performAutomaticCloudBackup(reason: "App backgrounded")
                deviceSync.enterBackground()
            }
        }
    }
}
