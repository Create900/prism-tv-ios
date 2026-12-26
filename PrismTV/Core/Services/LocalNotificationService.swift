import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

@MainActor
public final class LocalNotificationService {
    public static let sideloadlyReminderID = "com.prismtv.ios.sideloadly.reminder"

    public init() {}

    public func requestAuthorization() async -> Bool {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        let status = await Self.fetchAuthorizationStatus()
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
        #else
        return false
        #endif
    }

    public func requestAuthorizationIfNotDetermined() async {
        #if canImport(UserNotifications)
        let status = await Self.fetchAuthorizationStatus()
        if status == .notDetermined {
            _ = await requestAuthorization()
        }
        #endif
    }

    @discardableResult
    public func scheduleSideloadlyRenewalReminder(daysFromNow: Int = 6) async -> Bool {
        #if canImport(UserNotifications)
        let granted = await requestAuthorization()
        guard granted else { return false }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.sideloadlyReminderID])

        let content = UNMutableNotificationContent()
        content.title = "PrismTV İmza Yenileme Zamanı"
        content.body = "Sideloadly 7 günlük süresi dolmadan uygulamayı yeniden imzalayın veya Ayarlar'dan JSON yedeğinizi alın."
        content.sound = .default

        let seconds = TimeInterval(max(1, daysFromNow) * 86_400)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.sideloadlyReminderID,
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
        return true
        #else
        return false
        #endif
    }

    public func cancelSideloadlyReminder() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [Self.sideloadlyReminderID]
        )
        #endif
    }

    public func notifyDownloadCompleted(title: String) {
        #if canImport(UserNotifications)
        Task {
            let status = await Self.fetchAuthorizationStatus()
            guard status == .authorized || status == .provisional else {
                return
            }

            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = "İndirme Tamamlandı"
            content.body = "\(title) çevrimdışı izlenmeye hazır."
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "com.prismtv.ios.dl.done.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
        #else
        _ = title
        #endif
    }

    public func notifyDownloadFailed(title: String, error: String) {
        #if canImport(UserNotifications)
        Task {
            let status = await Self.fetchAuthorizationStatus()
            guard status == .authorized || status == .provisional else {
                return
            }

            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = "İndirme Başarısız"
            content.body = "\(title) indirilemedi: \(error)"
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "com.prismtv.ios.dl.fail.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
        #else
        _ = (title, error)
        #endif
    }

    #if canImport(UserNotifications)
    private nonisolated static func fetchAuthorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }
    #endif
}
