import Foundation

/// 모델이 제안한 일정. 사용자가 확인하기 전에는 아무것도 저장하지 않는다.
public struct EventDraft: Codable, Equatable, Sendable {
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let location: String?

    public init(title: String, start: Date, end: Date, isAllDay: Bool, location: String?) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
    }

    public var isValid: Bool { title.nonBlank != nil && (isAllDay ? end >= start : end > start) }

    public func isOver(at now: Date, calendar: Calendar) -> Bool {
        end.isOver(isAllDay: isAllDay, at: now, calendar: calendar)
    }

    public func with(title: String? = nil, end: Date? = nil, location: String? = nil) -> EventDraft {
        EventDraft(
            title: title ?? self.title, start: start, end: end ?? self.end, isAllDay: isAllDay,
            location: location ?? self.location)
    }

    /// 길이를 유지한 채 일정을 옮긴다.
    public func with(start: Date) -> EventDraft {
        let length = end.timeIntervalSince(self.start)
        return EventDraft(title: title, start: start, end: start + length, isAllDay: isAllDay, location: location)
    }

    /// 종일 일정을 해제하면 실제 시각이 필요하므로 오전 9시부터 10시로 정한다.
    public func with(isAllDay: Bool, calendar: Calendar) -> EventDraft {
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
        let needsTime = self.isAllDay && !isAllDay
        return EventDraft(
            title: title, start: needsTime ? morning : start, end: needsTime ? morning + 3_600 : end,
            isAllDay: isAllDay, location: location)
    }
}

extension Date {
    /// 시각이 없는 날짜는 그날이 끝나야 지난 것으로 본다.
    func isOver(isAllDay: Bool, at now: Date, calendar: Calendar) -> Bool {
        isAllDay ? self < calendar.startOfDay(for: now) : self <= now
    }

    /// 기한을 짧게 적은 글.
    func dueText(isAllDay: Bool, at now: Date, calendar: Calendar) -> String {
        if isOver(isAllDay: isAllDay, at: now, calendar: calendar) { return "기한 지남" }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let day = calendar.isDate(self, inSameDayAs: now) ? "오늘"
            : calendar.isDate(self, inSameDayAs: tomorrow) ? "내일"
            : korean(.dateTime.month().day(), calendar: calendar)
        return isAllDay ? day : "\(day) \(koreanTime(calendar: calendar))"
    }
}

public enum AgentIntent: Equatable, Sendable {
    case addEvent(EventDraft)
    case summarizeMail
    /// 비슷한 말까지 포함한 찾을 낱말.
    case searchDocuments([String])
    case reply(String)
}

/// 원본 메일과 그 요약이 함께 가진 값. 같은 메일인지 가릴 때 쓴다.
protocol MailIdentity {
    var id: String { get }
    var receivedAt: Date { get }
}

extension MailIdentity {
    func isSameMail(as other: some MailIdentity) -> Bool { id == other.id && receivedAt == other.receivedAt }
}

extension MailMessage: MailIdentity {}
extension MailDigestItem: MailIdentity {}

public struct MailMessage: Equatable, Identifiable, Sendable {
    public let id: String
    /// 보낸 메일이면 받는 사람.
    public let sender: String
    public let subject: String
    /// 보낸 메일이면 보낸 시각.
    public let receivedAt: Date
    public let body: String

    public init(id: String, sender: String, subject: String, receivedAt: Date, body: String) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.receivedAt = receivedAt
        self.body = body
    }
}

/// 요약한 메일. 본문이 채팅과 함께 저장되지 않도록 본문은 담지 않는다.
public struct MailDigestItem: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable {
        case high, normal, low
        /// 모델의 답을 읽지 못한 상태. 사용자가 메일을 직접 확인해야 한다.
        case failed
    }

    public let id: String
    public let sender: String
    public let subject: String
    public let receivedAt: Date
    public let status: Status
    public let summary: String
    public let action: String?
    /// 메일에서 찾은 일정. 메일의 글이 이후 프롬프트에 들어가지 않도록, 별도 메시지가 아니라 여기에 둔다.
    public let event: EventProposal?
    /// 이 요약을 쓴 `MailDigester.version`. 버전이 생기기 전의 요약이면 nil.
    let version: Int?

    init(
        id: String, sender: String, subject: String, receivedAt: Date, status: Status, summary: String, action: String?,
        event: EventProposal? = nil, version: Int? = nil
    ) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.receivedAt = receivedAt
        self.status = status
        self.summary = summary
        self.action = action
        self.event = event
        self.version = version
    }

    init(
        mail: MailMessage, status: Status, summary: String, action: String?, event: EventProposal? = nil, version: Int?
    ) {
        self.init(
            id: mail.id, sender: mail.sender, subject: mail.subject, receivedAt: mail.receivedAt,
            status: status, summary: summary, action: action, event: event, version: version)
    }

    /// 실패했거나, 예전 버전이거나, 본문을 읽지 못한 요약은 다시 시도할 만하다.
    var isReusable: Bool { version == MailDigester.version && status != .failed }

    func with(event: EventProposal?) -> MailDigestItem {
        MailDigestItem(
            id: id, sender: sender, subject: subject, receivedAt: receivedAt,
            status: status, summary: summary, action: action, event: event, version: version)
    }
}

public enum AgentError: LocalizedError, Equatable {
    case emptyRequest
    case unreadableResponse
    case missingTitle
    case invalidDate(String)
    case invalidTime(String)

    public var errorDescription: String? {
        switch self {
        case .emptyRequest: "내용을 입력해 주세요."
        case .unreadableResponse: "요청을 이해하지 못했습니다. 조금 더 구체적으로 적어 주세요."
        case .missingTitle: "일정 제목을 알 수 없습니다. 무슨 일정인지 함께 적어 주세요."
        case .invalidDate: "날짜를 알 수 없습니다. 예: 1월 5일 오후 3시"
        case .invalidTime: "시간을 알 수 없습니다. 예: 오후 3시"
        }
    }
}

/// 끝내 읽히지 않는 메일도 있으므로, 모델이 무한히 시도하지 않게 한다.
enum ModelRetry {
    static let maxAttempts = 3
}

public protocol LanguageModel: Sendable {
    /// 글이 늘어날 때마다, 그때까지 쓴 전체 글로 `onText`를 부른다.
    func respond(
        instructions: String, prompt: String, maxTokens: Int, onText: @Sendable (String) async -> Void
    ) async throws -> String
}

extension LanguageModel {
    func respond(instructions: String, prompt: String, maxTokens: Int) async throws -> String {
        try await respond(instructions: instructions, prompt: prompt, maxTokens: maxTokens) { _ in }
    }
}
