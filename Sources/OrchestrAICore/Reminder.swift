import Foundation

/// 미리 알림 하나. 사용자가 누르기 전에는 추가하지 않는다.
public struct ReminderDraft: Equatable, Sendable {
    public let title: String
    /// 기한이 없으면 nil.
    public let due: Date?
    public let isAllDay: Bool
    public let note: String?

    public init(title: String, due: Date?, isAllDay: Bool, note: String? = nil) {
        self.title = title
        self.due = due
        self.isAllDay = isAllDay
        self.note = note
    }

    public init(_ promise: Promise) {
        self.init(
            title: promise.title, due: promise.due, isAllDay: promise.isAllDay,
            note: [promise.recipient, promise.subject].filter { !$0.isEmpty }.joined(separator: " · ").nonBlank)
    }

    public init(_ task: MemoTask) { self.init(title: task.title, due: task.due, isAllDay: task.isAllDay) }

    public func dueText(at now: Date, calendar: Calendar) -> String? {
        due?.dueText(isAllDay: isAllDay, at: now, calendar: calendar)
    }

    public func isOverdue(at now: Date, calendar: Calendar) -> Bool {
        due?.isOver(isAllDay: isAllDay, at: now, calendar: calendar) ?? false
    }
}
