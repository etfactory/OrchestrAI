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
        let title: String?
        let date: String?
        let start: String?
        let end: String?
        let location: String?
    }

    private static let defaultDuration: TimeInterval = 60 * 60
    private let calendar: Calendar

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    func parse(_ output: String) throws -> ParsedIntent {
        let payload = try JSONExtractor.decode(Payload.self, from: output)
        switch payload.action {
        case "add_event":
            return .addEvent(try draft(from: payload))
        case "summarize_mail":
            return .summarizeMail
        case "reply":
            return .reply
        default:
            throw AgentError.unreadableResponse
        }
    }

    private func draft(from payload: Payload) throws -> EventDraft {
        guard let title = payload.title?.nonBlank else { throw AgentError.missingTitle }
        let day = try day(from: payload.date ?? "")
        let location = payload.location?.nonBlank

        guard let startText = payload.start?.nonBlank else {
            return EventDraft(title: title, start: day, end: day, isAllDay: true, location: location)
        }
        let start = try time(startText, on: day)
        let end = try payload.end?.nonBlank.map { try endTime($0, on: day, after: start) }
            ?? start.addingTimeInterval(Self.defaultDuration)
        return EventDraft(title: title, start: start, end: end, isAllDay: false, location: location)
    }

    private func day(from text: String) throws -> Date {
        guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
            let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { throw AgentError.invalidDate(text) }

        let components = DateComponents(calendar: calendar, year: year, month: month, day: day)
        guard components.isValidDate, let date = calendar.date(from: components) else {
            throw AgentError.invalidDate(text)
        }
        return date
    }

    private func time(_ text: String, on day: Date) throws -> Date {
        guard let match = text.wholeMatch(of: /(\d{1,2}):(\d{2})/),
            let hour = Int(match.1), let minute = Int(match.2),
            (0..<24).contains(hour), (0..<60).contains(minute),
            let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        else { throw AgentError.invalidTime(text) }
        return date
    }

    private func endTime(_ text: String, on day: Date, after start: Date) throws -> Date {
        let end = try time(text, on: day)
        guard end <= start else { return end }
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else {
            throw AgentError.invalidTime(text)
        }
        return try time(text, on: nextDay)
    }
}
