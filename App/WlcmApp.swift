import SwiftUI
import UserNotifications

@main struct WlcmApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(Watcher.shared)
                .preferredColorScheme(.dark)
                .tint(.mint2)
                .onOpenURL { url in // wlcm-app://transfer/<id>, from the shift card
                    guard url.host() == "transfer" else { return }
                    Watcher.shared.target = url.pathComponents.last.flatMap { Int($0) == nil ? nil : $0 }
                }
        }
        .onChange(of: phase) { _, now in
            Watcher.shared.active = now == .active
            if now == .active { Watcher.shared.resume() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Alerts.register()
        // the shift card's buttons run here, also when iOS starts the app only for that
        CardDesk.press = { press, item, action in await Watcher.shared.press(press, item, action) }
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let action = response.actionIdentifier, info = response.notification.request.content.userInfo
        Task { @MainActor in
            await Alerts.act(action, info)
            done()
        }
    }
}
