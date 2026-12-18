import Foundation
import UserNotifications

public enum SystemNotifier {
    private static let queue = DispatchQueue(label: "com.finderagent.notifier", qos: .utility)
    private static let lock = NSLock()
    private static var hasRequestedAuth = false

    private static var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public static func notify(enabled: Bool, title: String, body: String) {
        guard enabled else { return }
        if canUseUserNotifications {
            postNativeNotification(title: title, body: body)
        } else {
            postViaAppleScript(title: title, body: body)
        }
    }

    private static func postNativeNotification(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                enqueueNative(center: center, title: title, body: body)
            case .notDetermined:
                lock.lock()
                let shouldRequest = !hasRequestedAuth
                hasRequestedAuth = true
                lock.unlock()
                if shouldRequest {
                    center.requestAuthorization(options: [.alert]) { granted, _ in
                        if granted {
                            enqueueNative(center: center, title: title, body: body)
                        } else {
                            postViaAppleScript(title: title, body: body)
                        }
                    }
                } else {
                    postViaAppleScript(title: title, body: body)
                }
            default:
                postViaAppleScript(title: title, body: body)
            }
        }
    }

    private static func enqueueNative(center: UNUserNotificationCenter, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: "finderagent-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    private static func postViaAppleScript(title: String, body: String) {
        queue.async {
            let safeTitle = title
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let safeBody = body
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "display notification \"\(safeBody)\" with title \"\(safeTitle)\""]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            if (try? process.run()) != nil {
                process.waitUntilExit()
            }
        }
    }
}
