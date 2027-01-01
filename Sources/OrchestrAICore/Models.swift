import Foundation

/// A calendar event proposed by the model. Nothing is saved until the user confirms it.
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

    public func with(title: String? = nil, end: Date? = nil, location: String? = nil) -> EventDraft {
        EventDraft(
            title: title ?? self.title, start: start, end: end ?? self.end, isAllDay: isAllDay,
            location: location ?? self.location)
    }

    /// Moves the event, keeping its length.
    public func with(start: Date) -> EventDraft {
        let length = end.timeIntervalSince(self.start)
        return EventDraft(title: title, start: start, end: start + length, isAllDay: isAllDay, location: location)
    }

    /// An event that stops being all-day needs a real time, so it gets 9 to 10 in the morning.
    public func with(isAllDay: Bool, calendar: Calendar) -> EventDraft {
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) ?? start
        let needsTime = self.isAllDay && !isAllDay
        return EventDraft(
            title: title, start: needsTime ? morning : start, end: needsTime ? morning + 3_600 : end,
            isAllDay: isAllDay, location: location)
    }
}

public enum AgentIntent: Equatable, Sendable {
    case addEvent(EventDraft)
    case summarizeMail
    case reply(String)
}

public struct MailMessage: Equatable, Identifiable, Sendable {
    public let id: String
    public let sender: String
    public let subject: String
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

/// A summarized mail. The body is left out so that it is never stored with the chat.
public struct MailDigestItem: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable {
        case high, normal, low
        /// The model's answer could not be read, so the user should check the mail directly.
        case failed
    }

    public let id: String
    public let sender: String
    public let subject: String
    public let receivedAt: Date
    public let status: Status
    public let summary: String
    public let action: String?

    init(id: String, sender: String, subject: String, receivedAt: Date, status: Status, summary: String, action: String?) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.receivedAt = receivedAt
        self.status = status
        self.summary = summary
        self.action = action
    }

    init(mail: MailMessage, status: Status, summary: String, action: String?) {
        self.init(
            id: mail.id, sender: mail.sender, subject: mail.subject, receivedAt: mail.receivedAt,
            status: status, summary: summary, action: action)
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

public protocol LanguageModel: Sendable {
    func respond(instructions: String, prompt: String, maxTokens: Int) async throws -> String
}
