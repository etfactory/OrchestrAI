import EventKit
import Foundation
import OrchestrAICore

enum CalendarError: LocalizedError {
    case accessDenied, readingDenied, noCalendar

    var errorDescription: String? {
        switch self {
        case .accessDenied: "캘린더 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 캘린더에서 OrchestrAI를 허용해 주세요."
        case .readingDenied: "캘린더를 읽을 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 캘린더에서 OrchestrAI에 전체 접근을 허용해 주세요."
        case .noCalendar: "일정을 저장할 기본 캘린더가 없습니다. 캘린더 앱에서 기본 캘린더를 정해 주세요."
        }
    }
}

/// 일정을 추가한다. 기존 일정은 사용자가 오늘 화면에서 허용했을 때만 읽는다.
@MainActor
final class CalendarService {
    private static let maxTitleLength = 100
    private let store = EKEventStore()

    private var mayRead: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestReading() async throws {
        // 읽기를 거절해도 일정 추가는 계속 쓸 수 있도록 쓰기 권한을 먼저 받는다.
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            guard try await store.requestWriteOnlyAccessToEvents() else { throw CalendarError.accessDenied }
        }
        guard try await store.requestFullAccessToEvents(), mayRead else { throw CalendarError.readingDenied }
        // 쓰기 권한만 있을 때 연 저장소에는 기존 일정이 보이지 않을 수 있다.
        store.reset()
    }

    /// 읽을 권한이 없으면 nil. 취소되었거나 거절한 일정은 뺀다.
    func events(from now: Date, days: Int, calendar: Calendar) -> [EventDraft]? {
        guard mayRead else { return nil }
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: days, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { event in
                event.status != .canceled
                    && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true
            }
            .map {
                EventDraft(
                    title: ($0.title ?? "").singleLine(maxLength: Self.maxTitleLength).nonBlank ?? "제목 없음",
                    start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, location: $0.location)
            }
    }

    func add(_ draft: EventDraft) async throws {
        // 이미 읽기까지 허용했으면 쓰기 권한을 따로 묻지 않는다.
        if !mayRead, try await !store.requestWriteOnlyAccessToEvents() { throw CalendarError.accessDenied }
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
