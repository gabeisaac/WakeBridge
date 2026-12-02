import UserNotifications
import WakeBridgeCore

enum WakeNotifier {
    static func prepare() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func announce(name: String, phase: DevicePhase) {
        let body: String
        if phase.isOnline || phase.isFailed {
            body = phase.detail
        } else {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
