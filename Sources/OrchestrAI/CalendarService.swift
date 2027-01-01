import EventKit
import Foundation
import OrchestrAICore

enum CalendarError: LocalizedError {
    case accessDenied, noCalendar

    var errorDescription: String? {
        switch self {
        case .accessDenied: "캘린더 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 캘린더에서 OrchestrAI를 허용해 주세요."
        case .noCalendar: "일정을 저장할 기본 캘린더가 없습니다. 캘린더 앱에서 기본 캘린더를 정해 주세요."
        }
    }
}

/// Adds events only. It asks for write-only access, so it cannot read existing events.
@MainActor
final class CalendarService {
    private let store = EKEventStore()

    func add(_ draft: EventDraft) async throws {
        guard try await store.requestWriteOnlyAccessToEvents() else { throw CalendarError.accessDenied }
        guard let calendar = store.defaultCalendarForNewEvents else { throw CalendarError.noCalendar }
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.isAllDay = draft.isAllDay
        event.location = draft.location
        event.calendar = calendar
        try store.save(event, span: .thisEvent)
    }
}
