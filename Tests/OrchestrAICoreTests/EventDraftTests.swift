import Foundation
import Testing
@testable import OrchestrAICore

struct EventDraftTests {
    private let timed = EventDraft(
        title: "회의", start: Fixture.date(2027, 1, 3, 15), end: Fixture.date(2027, 1, 3, 16, 30), isAllDay: false, location: nil)

    @Test func movingStartKeepsDuration() {
        let moved = timed.with(start: Fixture.date(2027, 1, 4, 10))
        #expect(moved.end == Fixture.date(2027, 1, 4, 11, 30))
    }

    @Test func turningOffAllDayGivesOneHourInTheMorning() {
        let day = EventDraft(title: "휴가", start: Fixture.date(2027, 1, 8), end: Fixture.date(2027, 1, 8), isAllDay: true, location: nil)
        let result = day.with(isAllDay: false, calendar: Fixture.calendar)
        #expect(result.start == Fixture.date(2027, 1, 8, 9))
        #expect(result.end == Fixture.date(2027, 1, 8, 10))
    }

    @Test func validatesTitleAndOrder() {
        #expect(timed.isValid)
        #expect(!timed.with(title: "  ").isValid)
        #expect(!timed.with(end: timed.start).isValid)
    }
}

struct MailPayloadTests {
    @Test func decodesMailListWithTotal() throws {
        let json = #"{"total":25,"mails":[{"id":"7","sender":"a@example.com","subject":"제목","date":"2027-01-02T00:30:00.000Z","body":"본문"}]}"#
        let batch = try MailBatch(json: Data(json.utf8))
        #expect(batch.totalCount == 25)
        #expect(batch.messages.first?.receivedAt == Fixture.date(2027, 1, 2, 9, 30))
    }

    @Test func rejectsMalformedList() {
        #expect(throws: (any Error).self) { try MailBatch(json: Data("{}".utf8)) }
    }
}
