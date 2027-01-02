import EventKit
import Foundation
import OrchestrAICore

enum ReminderError: LocalizedError {
    case accessDenied, noList

    var errorDescription: String? {
        switch self {
        case .accessDenied: "미리 알림 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 미리 알림에서 OrchestrAI를 허용해 주세요."
        case .noList: "추가할 기본 목록이 없습니다. 미리 알림 앱에서 목록을 하나 만들어 주세요."
        }
    }
}

/// 미리 알림을 읽고 추가한다. 이미 있는 것을 고치거나 지우지 않는다.
@MainActor
final class ReminderService {
    nonisolated private static let maxTitleLength = 100
    private let store = EKEventStore()

    private var mayUse: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// 미리 알림에는 추가만 허용하는 권한이 없다.
    func requestAccess() async throws {
        guard !mayUse else { return }
        guard try await store.requestFullAccessToReminders(), mayUse else { throw ReminderError.accessDenied }
        store.reset()
    }

    /// 오늘까지가 기한인 끝내지 않은 것. 권한이 없으면 nil.
    func due(by now: Date, calendar: Calendar) async -> [ReminderDraft]? {
        guard mayUse, let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: tomorrow, calendars: nil)
        return await withCheckedContinuation { continuation in
            // EventKit은 메인이 아닌 스레드에서 답하므로, 이 클래스의 격리를 물려받으면 앱이 꺼진다.
            store.fetchReminders(matching: predicate) { @Sendable reminders in
                let drafts = (reminders ?? []).compactMap { reminder -> ReminderDraft? in
                    guard let parts = reminder.dueDateComponents, let due = calendar.date(from: parts), due < tomorrow
                    else { return nil }
                    return ReminderDraft(
                        title: (reminder.title ?? "").singleLine(maxLength: Self.maxTitleLength).nonBlank ?? "제목 없음", due: due,
                        isAllDay: parts.hour == nil)
                }
                continuation.resume(returning: drafts.sorted { ($0.due ?? .distantPast) < ($1.due ?? .distantPast) })
            }
        }
    }

    func add(_ draft: ReminderDraft, calendar: Calendar) async throws {
        try await requestAccess()
        guard let list = store.defaultCalendarForNewReminders() else { throw ReminderError.noList }
        let reminder = EKReminder(eventStore: store)
        reminder.title = draft.title
        reminder.notes = draft.note
        reminder.calendar = list
        if let due = draft.due {
            let parts: Set<Calendar.Component> = draft.isAllDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
            reminder.dueDateComponents = calendar.dateComponents(parts, from: due)
            if !draft.isAllDay { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
        }
        try store.save(reminder, commit: true)
    }
}
