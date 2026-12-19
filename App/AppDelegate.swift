import UIKit

/// Registers for the silent pushes and refreshes when one arrives.
final class AppDelegate: NSObject, UIApplicationDelegate {
    var onPush: (() async -> Void)?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if HabitCloud.isEnabled { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            await onPush?()
            completionHandler(.newData)
        }
    }
}
