import Foundation

/// What the model chose to do, before any reply is written.
enum ParsedIntent: Equatable {
    case addEvent(EventDraft)
    case summarizeMail
    case reply
}

struct IntentParser: Sendable {
    private struct Payload: Decodable {
        let action: String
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
        case "reply":
            return .reply
        default:
            throw AgentError.unreadableResponse
        }
    }
}
