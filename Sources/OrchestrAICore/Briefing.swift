import Foundation

/// 알림에 들어갈 글.
public struct Announcement: Equatable, Sendable {
    private static let maxTitleLength = 60
    private static let maxBodyLength = 160
    private static let maxListed = 3

    public let title: String
    public let body: String

    public static let nothingToReport = Announcement(briefing: "확인할 메일과 가까운 일정이 없습니다.")

    init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    init(briefing body: String) { self.init(title: "오늘의 브리핑", body: body) }

    /// 급한 메일이 없으면 nil.
    public init?(urgent items: [InboxItem]) {
        guard let first = items.first else { return nil }
        // 제목은 모르는 사람이 쓴 글이므로 짧은 한 줄로 자른다.
        let subjects = items.map { $0.mail.subject.singleLine(maxLength: Self.maxTitleLength) }
        guard items.count > 1 else {
            self.init(title: subjects[0], body: first.mail.summary.singleLine(maxLength: Self.maxBodyLength))
            return
        }
        self.init(title: "중요한 메일 \(items.count)통", body: Self.list(subjects))
    }

    /// 알릴 약속이 없으면 nil.
    public init?(reminding promises: [Promise], at now: Date, calendar: Calendar) {
        guard let first = promises.first else { return nil }
        guard promises.count > 1 else {
            let due = first.dueText(at: now, calendar: calendar).map { "\($0)까지" }
            let details = [due, first.recipient.nonBlank].compactMap(\.self)
            self.init(title: "지킬 약속: \(first.title)", body: details.joined(separator: " · "))
            return
        }
        self.init(title: "지킬 약속 \(promises.count)건", body: Self.list(promises.map(\.title)))
    }

    static func list(_ names: [String]) -> String {
        let shown = names.prefix(maxListed).joined(separator: ", ")
        return names.count > maxListed ? "\(shown) 외 \(names.count - maxListed)건" : shown
    }
}

extension ChatLibrary {
    /// 급한 메일은 일정이 이 시간 안에 있거나, 날짜 없이 답을 기다리는 메일이다.
    private static let urgentPeriod: TimeInterval = 48 * 60 * 60

    public func urgentMail(at now: Date, calendar: Calendar) -> [InboxItem] {
        waitingMail(at: now, calendar: calendar).filter { item in
            guard item.mail.status == .high, standing(of: item.mail.sender, at: now) != .ignored else { return false }
            return item.openEvent(at: now, calendar: calendar).map { $0.draft.start <= now + Self.urgentPeriod } ?? true
        }
    }

    /// 알릴 것이 없으면 nil. 이 앱에서 다룬 일정만 안다.
    /// OrchestrAI는 캘린더를 읽을 수 없다.
    public func briefing(at now: Date, calendar: Calendar, includesPromises: Bool = false) -> Announcement? {
        let waiting = waitingMail(at: now, calendar: calendar).count
        let days = [("오늘", now), ("내일", calendar.date(byAdding: .day, value: 1, to: now) ?? now)]
        let pressing = includesPromises ? pressingPromises(at: now, calendar: calendar) : []
        let promises = pressing.map {
            "\($0.title)(\($0.dueText(at: now, calendar: calendar) ?? ""))"
        }
        let counted = (waiting > 0 ? ["확인할 메일 \(waiting)통"] : [])
            + (promises.isEmpty ? [] : ["지킬 약속: \(Announcement.list(promises))"])
        let lines = counted + days.compactMap { name, day in
            let names = events(on: day, now: now, calendar: calendar).map { Self.label(for: $0, calendar: calendar) }
            return names.isEmpty ? nil : "\(name): \(Announcement.list(names))"
        }
        return lines.isEmpty ? nil : Announcement(briefing: lines.joined(separator: "\n"))
    }

    private func events(on day: Date, now: Date, calendar: Calendar) -> [EventProposal] {
        let fromMail = inbox.filter { !$0.isDone }.compactMap(\.mail.event).filter { $0.status != .dismissed }
        let typed = chats.flatMap(\.messages).compactMap { $0.content.event(mailID: nil) }.filter { $0.status == .saved }
        return (fromMail + typed)
            .filter { calendar.isDate($0.draft.start, inSameDayAs: day) && !$0.draft.isOver(at: now, calendar: calendar) }
            .sorted { $0.draft.start < $1.draft.start }
    }

    private static func label(for event: EventProposal, calendar: Calendar) -> String {
        let draft = event.draft
        // 메일에서 찾았지만 사용자가 아직 캘린더에 추가하지 않은 일정.
        let mark = event.status == .pending ? "(미확인)" : ""
        guard !draft.isAllDay else { return draft.title + mark }
        return "\(draft.title)\(mark) \(draft.start.koreanTime(calendar: calendar))"
    }
}

/// 아침 브리핑이 나타나는 조건. 정한 시각이 지나고 누군가 Mac을 쓸 때 하루 한 번.
public enum BriefingRule {
    static let maxIdleSeconds: TimeInterval = 2 * 60

    public static func isDue(
        now: Date, minuteOfDay: Int, lastBriefing: Date?, idleSeconds: TimeInterval, calendar: Calendar
    ) -> Bool {
        guard idleSeconds < maxIdleSeconds, isPast(minuteOfDay, now: now, calendar: calendar) else { return false }
        return lastBriefing.map { !calendar.isDate($0, inSameDayAs: now) } ?? true
    }

    /// 정한 시각이 지난 뒤에 켜면 오늘 브리핑은 이미 받은 것으로 본다.
    public static func initialBriefing(now: Date, minuteOfDay: Int, calendar: Calendar) -> Date? {
        isPast(minuteOfDay, now: now, calendar: calendar) ? now : nil
    }

    private static func isPast(_ minuteOfDay: Int, now: Date, calendar: Calendar) -> Bool {
        calendar.minuteOfDay(of: now) >= minuteOfDay
    }
}

extension Calendar {
    /// 자정부터 센 분.
    public func minuteOfDay(of date: Date) -> Int {
        let parts = dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// 그날의 정한 시각. 자정부터 센 분으로 받는다.
    public func date(atMinute minute: Int, of day: Date) -> Date {
        date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day
    }
}
