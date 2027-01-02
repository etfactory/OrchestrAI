import OrchestrAICore
import UserNotifications

/// 알림을 보여 주고, 알림을 누르면 알려 준다.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    /// 누른 알림의 ID를 받는다.
    var onOpen: (String) -> Void = { _ in }

    /// 앱 실행이 끝나기 전에 불러야 한다. 그러지 않으면 앱을 실행시킨 알림 클릭을 놓친다.
    func start() { center.delegate = self }

    /// 처음에는 사용자에게 묻고, 그 뒤에는 사용자가 정한 답을 돌려준다.
    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    /// ID가 같은 새 알림은 이전 알림을 대신한다.
    func show(_ announcement: Announcement, id: String = UUID().uuidString) async throws {
        let content = UNMutableNotificationContent()
        content.title = announcement.title
        content.body = announcement.body
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let id = response.notification.request.identifier
        await MainActor.run { onOpen(id) }
    }
}
