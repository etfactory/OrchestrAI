import Foundation

/// 모델이 쓴 형식 그대로의 일정.
struct EventPayload: Decodable {
    let title: String?
    let date: String?
    let start: String?
    let end: String?
    let location: String?
}

/// 모델이 쓴 날짜와 시각을 확인해 일정 초안으로 바꾼다.
struct EventParser: Sendable {
    private static let defaultDuration: TimeInterval = 60 * 60
    private let calendar: Calendar

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    func draft(from payload: EventPayload) throws -> EventDraft {
        guard let title = payload.title?.modelValue else { throw AgentError.missingTitle }
        let day = try day(from: payload.date ?? "")
        let location = payload.location?.modelValue

        guard let startText = payload.start?.modelValue else {
            return EventDraft(title: title, start: day, end: day, isAllDay: true, location: location)
        }
        let start = try time(startText, on: day)
        let end = try payload.end?.modelValue.map { try endTime($0, on: day, after: start) }
            ?? start.addingTimeInterval(Self.defaultDuration)
        return EventDraft(title: title, start: start, end: end, isAllDay: false, location: location)
    }

    /// 시각을 읽을 수 없으면 날짜만 쓴다. 날짜를 읽을 수 없거나 `after`의 날보다 앞서면 nil.
    func due(date: String?, time: String?, after: Date) -> (start: Date, isAllDay: Bool)? {
        let drafts = [time, nil].lazy.compactMap { time in
            try? draft(from: EventPayload(title: "기한", date: date, start: time, end: nil, location: nil))
        }
        return drafts.first.flatMap { $0.start < calendar.startOfDay(for: after) ? nil : ($0.start, $0.isAllDay) }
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
