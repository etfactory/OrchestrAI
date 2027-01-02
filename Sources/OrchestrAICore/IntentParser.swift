import Foundation

/// 답을 쓰기 전에 모델이 고른 할 일.
enum ParsedIntent: Equatable {
    case addEvent(EventDraft)
    case summarizeMail
    case searchDocuments([String])
    case reply
}

struct IntentParser: Sendable {
    private struct Payload: Decodable {
        let action: String
        let words: [String]?
    }

    private let events: EventParser

    init(calendar: Calendar) {
        events = EventParser(calendar: calendar)
    }

    func parse(_ output: String) throws -> ParsedIntent {
        let payload = try JSONExtractor.decode(Payload.self, from: output)
        switch payload.action {
        case "add_event":
            return .addEvent(try events.draft(from: JSONExtractor.decode(EventPayload.self, from: output)))
        case "summarize_mail":
            return .summarizeMail
        case "search_documents":
            return .searchDocuments(payload.words ?? [])
        case "reply":
            return .reply
        default:
            throw AgentError.unreadableResponse
        }
    }
}
