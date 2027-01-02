import Foundation
import Testing
@testable import OrchestrAICore

struct BriefingTests {
    private let now = Fixture.date(2027, 1, 4, 8)
    private let calendar = Fixture.calendar

    private func draft(_ title: String, _ start: Date, allDay: Bool = false) -> EventDraft {
        EventDraft(title: title, start: start, end: allDay ? start : start + 3_600, isAllDay: allDay, location: nil)
    }

    private func item(
        _ id: String, _ status: MailDigestItem.Status = .high, _ event: EventDraft? = nil, _ decision: EventStatus = .pending,
        subject: String = "제목"
    ) -> MailDigestItem {
        Fixture.digestItem(
            id, status, event: event.map { EventProposal(draft: $0, status: decision) }, subject: subject,
            summary: "요약 \(id)", receivedAt: now - 3_600)
    }

    private func briefing(_ items: [MailDigestItem], chats: [Chat] = []) -> String? {
        ChatLibrary(chats: chats).receiving(items, now: now).briefing(at: now, calendar: calendar)?.body
    }

    @Test func staysSilentWhenThereIsNothingToSay() {
        #expect(briefing([]) == nil)
        #expect(briefing([item("ad", .low)]) == nil)
    }

    @Test func countsWaitingMailAndListsTodayAndTomorrow() {
        let text = briefing([
            item("1", .high, draft("보고서 마감", Fixture.date(2027, 1, 4), allDay: true)),
            item("2", .normal, draft("면접", Fixture.date(2027, 1, 4, 14, 30)), .saved),
            item("3", .normal, draft("치과", Fixture.date(2027, 1, 5, 9)), .saved),
            item("4", .normal, draft("먼 일정", Fixture.date(2027, 1, 9, 9)), .saved),
            item("5", .normal, draft("거절한 일정", Fixture.date(2027, 1, 4, 10)), .dismissed),
        ])
        #expect(text == "확인할 메일 1통\n오늘: 보고서 마감(미확인), 면접 오후 2:30\n내일: 치과 오전 9:00")
    }

    @Test func usesTheCalendarWithoutRepeatingSavedEvents() {
        let today = Fixture.date(2027, 1, 4)
        let library = ChatLibrary().receiving([
            item("1", .normal, draft("면접", Fixture.date(2027, 1, 4, 14)), .saved),
            item("2", .normal, draft("점심", Fixture.date(2027, 1, 4, 12))),
            item("3", .normal, draft("회의", Fixture.date(2027, 1, 4, 10))),
        ], now: now)
        let trip = EventDraft(
            title: "출장", start: Fixture.date(2027, 1, 3), end: Fixture.date(2027, 1, 5), isAllDay: true, location: nil)
        let known = [
            trip, draft("면접", Fixture.date(2027, 1, 4, 14)), draft("회의", Fixture.date(2027, 1, 4, 10)),
            draft("지난 일정", Fixture.date(2027, 1, 4, 5)),
        ]
        let events = library.events(on: today, now: now, calendar: calendar, in: known)
        #expect(events.map(\.draft.title) == ["출장", "회의", "점심", "면접"])
        #expect(events.map { $0.draft.timeText(on: today, calendar: calendar) } == ["종일", "오전 10:00", "오후 12:00", "오후 2:00"])
        let workshop = EventDraft(
            title: "워크숍", start: now - 18 * 3_600, end: now + 3_600, isAllDay: false, location: nil)
        #expect(ChatLibrary().briefing(at: now, calendar: calendar, calendarEvents: [workshop])?.body == "오늘: 워크숍 계속")
        #expect(library.events(on: today + 3 * 86_400, now: now, calendar: calendar, in: known).isEmpty)
    }

    @Test func saysSoWhenTheNewsDidNotArrive() {
        let text = ChatLibrary().briefing(at: now, calendar: calendar, outside: OutsideReport(problems: ["실패"]))?.body
        #expect(text == "일부 날씨나 뉴스를 가져오지 못했습니다.")
    }

    @Test func addsWeatherAndTheFirstHeadline() throws {
        let weather = try #require(Weather(json: Data("""
            {"current":{"temperature_2m":1},"daily":{"weather_code":[0],"temperature_2m_max":[3],"temperature_2m_min":[-2],
            "precipitation_probability_max":[10]}}
            """.utf8)))
        let headlines = ["첫 소식", "둘째"].map { Headline(title: $0, link: URL(string: "https://example.com")!, source: .sbs) }
        let text = ChatLibrary().briefing(
            at: now, calendar: calendar, outside: OutsideReport(weather: weather, headlines: headlines))?.body
        #expect(text == "맑음, 최저 -2° 최고 3°, 강수 확률 10%\n뉴스: 첫 소식")
    }

    @Test func remembersSavedEventsFromOldMailUntilTheyAreOver() {
        let event = item("1", .normal, draft("먼 회의", Fixture.date(2027, 1, 18, 9)), .saved)
        let library = ChatLibrary().receiving([event], now: now)
        let day = Fixture.date(2027, 1, 18, 8)
        #expect(library.receiving([], now: day).briefing(at: day, calendar: calendar)?.body == "오늘: 먼 회의 오전 9:00")
        #expect(library.receiving([], now: Fixture.date(2027, 1, 20)).inbox.isEmpty)
    }

    @Test func includesSavedEventsTypedInChat() {
        let saved = ChatMessage(role: .assistant, content: .event(draft("저녁 약속", Fixture.date(2027, 1, 4, 19)), .saved))
        let open = ChatMessage(role: .assistant, content: .event(draft("미정", Fixture.date(2027, 1, 4, 20)), .pending))
        #expect(briefing([], chats: [Chat().appending(saved).appending(open)]) == "오늘: 저녁 약속 오후 7:00")
    }

    @Test func leavesOutWhatIsOverAndShortensLongLists() {
        let over = item("0", .normal, draft("새벽", Fixture.date(2027, 1, 4, 5)), .saved)
        let many = (1...5).map { item("\($0)", .normal, draft("일정\($0)", Fixture.date(2027, 1, 4, 9 + $0)), .saved) }
        #expect(briefing([over] + many) == "오늘: 일정1 오전 10:00, 일정2 오전 11:00, 일정3 오후 12:00 외 2건")
    }

    @Test func findsMailThatCannotWaitForTheMorning() {
        let library = ChatLibrary().receiving([
            item("reply"),
            item("soon", .high, draft("내일 마감", Fixture.date(2027, 1, 5), allDay: true)),
            item("later", .high, draft("다음 주", Fixture.date(2027, 1, 12, 9))),
            item("note", .normal, draft("오늘", Fixture.date(2027, 1, 4, 12))),
            item("broken", .failed),
            item("done", .high, draft("오늘", Fixture.date(2027, 1, 4, 12)), .saved),
        ], now: now)
        #expect(library.urgentMail(at: now, calendar: calendar).map(\.id) == ["reply", "soon"])
    }

    @Test func alertShowsOneMailInFullAndSeveralAsAList() {
        let items = ChatLibrary().receiving([item("1", subject: "계약\n확인"), item("2", subject: "결제")], now: now).inbox
        #expect(Announcement(urgent: []) == nil)
        #expect(Announcement(urgent: [items[0]]) == Announcement(title: "계약 확인", body: "요약 1"))
        #expect(Announcement(urgent: items) == Announcement(title: "중요한 메일 2통", body: "계약 확인, 결제"))
    }
}

struct BriefingRuleTests {
    private func isDue(_ now: Date, last: Date? = nil, idle: TimeInterval = 5) -> Bool {
        BriefingRule.isDue(now: now, minuteOfDay: 8 * 60, lastBriefing: last, idleSeconds: idle, calendar: Fixture.calendar)
    }

    @Test func comesOnceADayAfterTheChosenTime() {
        #expect(!isDue(Fixture.date(2027, 1, 4, 7, 59)))
        #expect(isDue(Fixture.date(2027, 1, 4, 8)))
        #expect(isDue(Fixture.date(2027, 1, 4, 13), last: Fixture.date(2027, 1, 3, 8)))
        #expect(!isDue(Fixture.date(2027, 1, 4, 13), last: Fixture.date(2027, 1, 4, 8)))
    }

    @Test func waitsUntilSomeoneIsThere() {
        #expect(!isDue(Fixture.date(2027, 1, 4, 8), idle: 900))
    }

    @Test func startsTomorrowWhenTurnedOnAfterTheTime() {
        let calendar = Fixture.calendar
        let late = Fixture.date(2027, 1, 4, 15)
        #expect(BriefingRule.initialBriefing(now: late, minuteOfDay: 480, calendar: calendar) == late)
        #expect(BriefingRule.initialBriefing(now: Fixture.date(2027, 1, 4, 7), minuteOfDay: 480, calendar: calendar) == nil)
    }

    @Test func morningWorkMayRunWhileTheMacIsInUse() {
        func mac(power: Bool = true) -> MacConditions {
            MacConditions(isOnPower: power, idleSeconds: 0, isMailOpen: true, isStrained: false)
        }
        #expect(AutomationRule.allowsMorningWork(mac()))
        #expect(!AutomationRule.allowsMorningWork(mac(power: false)))
    }
}
