import Foundation
import Testing
@testable import OrchestrAICore

struct IntentParserTests {
    private let parser = IntentParser(calendar: Fixture.calendar)

    private func event(_ json: String) throws -> EventDraft {
        guard case .addEvent(let draft) = try parser.parse(json) else {
            throw AgentError.unreadableResponse
        }
        return draft
    }

    @Test func parsesTimedEventWithExplicitEnd() throws {
        let draft = try event(#"{"action":"add_event","title":"치과","date":"2027-01-03","start":"15:00","end":"16:30","location":"강남"}"#)
        #expect(draft.title == "치과")
        #expect(draft.start == Fixture.date(2027, 1, 3, 15))
        #expect(draft.end == Fixture.date(2027, 1, 3, 16, 30))
        #expect(draft.location == "강남")
        #expect(!draft.isAllDay)
    }

    @Test func defaultsToOneHourWhenEndIsMissing() throws {
        let draft = try event(#"{"action":"add_event","title":"회의","date":"2027-01-03","start":"23:30","end":null}"#)
        #expect(draft.end == Fixture.date(2027, 1, 4, 0, 30))
    }

    @Test func rollsEndToNextDayWhenItPrecedesStart() throws {
        let draft = try event(#"{"action":"add_event","title":"야간 작업","date":"2027-01-03","start":"22:00","end":"02:00"}"#)
        #expect(draft.end == Fixture.date(2027, 1, 4, 2))
    }

    @Test func createsAllDayEventWhenStartIsMissing() throws {
        let draft = try event(#"{"action":"add_event","title":"휴가","date":"2027-01-08"}"#)
        #expect(draft.isAllDay)
        #expect(draft.start == Fixture.date(2027, 1, 8))
    }

    @Test func readsJSONWrappedInCodeFenceAndProse() throws {
        let output = "네, 알겠습니다.\n```json\n{\"action\":\"summarize_mail\"}\n```"
        #expect(try parser.parse(output) == .summarizeMail)
        #expect(try parser.parse(#"{"action":"reply"}"#) == .reply)
    }

    @Test func keepsBracesInsideStrings() throws {
        let draft = try event(#"{"action":"add_event","title":"중괄호 } 포함 \" 따옴표","date":"2027-01-03"}"#)
        #expect(draft.title == "중괄호 } 포함 \" 따옴표")
    }

    @Test(arguments: ["2027-02-30", "내일", "2027-13-01", ""])
    func rejectsInvalidDate(_ date: String) {
        #expect(throws: AgentError.invalidDate(date)) {
            try parser.parse(#"{"action":"add_event","title":"회의","date":"\#(date)","start":"10:00"}"#)
        }
    }

    @Test(arguments: ["25:00", "오후 3시", "10:75"])
    func rejectsInvalidTime(_ time: String) {
        #expect(throws: AgentError.invalidTime(time)) {
            try parser.parse(#"{"action":"add_event","title":"회의","date":"2027-01-03","start":"\#(time)"}"#)
        }
    }

    @Test func rejectsBlankTitle() {
        #expect(throws: AgentError.missingTitle) {
            try parser.parse(#"{"action":"add_event","title":"  ","date":"2027-01-03"}"#)
        }
    }

    @Test(arguments: ["일정을 추가했습니다", "{\"action\":", #"{"action":"delete_files"}"#])
    func rejectsUnreadableOutput(_ output: String) {
        #expect(throws: AgentError.unreadableResponse) { try parser.parse(output) }
    }
}
