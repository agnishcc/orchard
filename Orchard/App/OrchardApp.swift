import SwiftData
import SwiftUI
import UIKit
@preconcurrency import UserNotifications

final class OrchardAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared
        return true
    }
}

@main
struct OrchardApp: App {
    @UIApplicationDelegateAdaptor(OrchardAppDelegate.self) private var appDelegate

    @State private var router = AppRouter.shared
    @State private var appSettings = AppSettings.shared

    init() {
        WatteryRuntime.bootstrap()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .watteryEnvironment()
                .botqEnvironment()
                .emilyEnvironment()
                .ciggyEnvironment()
                .aiUsageEnvironment()
                .walletLeakEnvironment()
                .environment(appSettings)
                .environment(router)
        }
    }
}
