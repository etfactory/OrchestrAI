import Foundation
import Testing
@testable import OrchestrAICore

struct PromiseFinderTests {
    private func find(_ output: String, body: String = "금요일까지 보내드릴게요.") async throws -> (PromiseFinder.Result, [String]) {
        let model = ScriptedModel([.success(output)])
        let result = try await PromiseFinder(model: model, calendar: Fixture.calendar).find(in: Fixture.mail(body: body))
        return (result, await model.prompts)
    }

    @Test func readsPromisesWithAndWithoutADate() async throws {
        let (result, _) = try await find("""
            {"promises":[{"title":"견적서 보내기","date":"2027-01-08","time":null},
            {"title":"전화하기","date":"2027-01-04","time":"15:00"},{"title":"자료 찾기","date":null,"time":null}]}
            """)
        guard case .found(let promises) = result else { Issue.record("찾지 못함"); return }
        #expect(promises.map(\.title) == ["견적서 보내기", "전화하기", "자료 찾기"])
        #expect(promises.map(\.due) == [Fixture.date(2027, 1, 8), Fixture.date(2027, 1, 4, 15), nil])
        #expect(promises.map(\.isAllDay) == [true, false, true])
        #expect(Set(promises.map(\.id)).count == 3)
    }

    @Test func keepsTheDayWhenTheTimeIsWrongAndIgnoresPastDates() async throws {
        let (result, _) = try await find("""
            {"promises":[{"title":"견적서","date":"2027-01-08","time":"24:00"},{"title":"자료","date":"2026-01-08","time":null}]}
            """)
        guard case .found(let promises) = result else { Issue.record("찾지 못함"); return }
        #expect(promises.map(\.due) == [Fixture.date(2027, 1, 8), nil])
    }

    @Test func mailWithoutPromisesIsNotAFailure() async throws {
        #expect(try await find(#"{"promises":[]}"#).0 == .found([]))
    }

    @Test func unreadableAnswerIsAFailure() async throws {
        #expect(try await find("모르겠습니다").0 == .failed)
    }

    @Test func neverShowsTheModelWhatOthersWrote() async throws {
        let (_, prompts) = try await find(#"{"promises":[]}"#, body: "확인했습니다.\n2027. 1. 2. 오후 3:12, 김 <k@example.com> 작성:\n월요일까지 드릴게요")
        #expect(prompts[0].contains("확인했습니다."))
        #expect(!prompts[0].contains("월요일까지"))
    }

    @Test func spendsNoTimeOnMailWithOnlyAQuote() async throws {
        let model = ScriptedModel([])
        let result = try await PromiseFinder(model: model, calendar: Fixture.calendar).find(in: Fixture.mail(body: "> 부탁드립니다"))
        #expect(result == .found([]))
        #expect(await model.prompts.isEmpty)
    }
}

struct MailQuoteTests {
    @Test(arguments: [
        "On Jan 2, 2027, at 3:00 PM, Kim <k@example.com> wrote:",
        "2027년 1월 2일 (토) 오후 3:12, 김 <k@example.com>님이 작성:",
        "-----Original Message-----",
        "보낸 사람: 김 <k@example.com>",
        "From: Kim <k@example.com>",
    ])
    func cutsEverythingFromTheQuoteHeader(header: String) {
        #expect("내 답장\n\(header)\n상대방 글".withoutQuotedMail == "내 답장")
    }

    @Test(arguments: ["\r\n", "\r", "\u{2028}"])
    func understandsEveryKindOfLineBreak(lineBreak: String) {
        let body = ["내 답장", "From: Kim <k@example.com>", "상대방 글"].joined(separator: lineBreak)
        #expect(body.withoutQuotedMail == "내 답장")
    }

    @Test func dropsMarkedLinesAndKeepsOrdinaryText() {
        #expect("> 질문\n내 답\n>> 더".withoutQuotedMail == "내 답")
        #expect("보고서 작성:\n1. 표".withoutQuotedMail == "보고서 작성:\n1. 표")
    }
}

struct PromiseLibraryTests {
    private let calendar = Fixture.calendar
    private let sentAt = Fixture.date(2027, 1, 2)

    private func promise(_ id: String = "1", due: Date?, allDay: Bool = false, sentAt: Date? = nil) -> Promise {
        Promise(
            id: id, title: "약속\(id)", due: due, isAllDay: allDay, recipient: "김", subject: "제목", sentAt: sentAt ?? self.sentAt)
    }

    private func library(_ promises: [Promise]) -> ChatLibrary {
        ChatLibrary().recording(.found(promises), for: Fixture.mail(), now: sentAt)
    }

    @Test func remindsOnceADayBefore() {
        let start = library([promise(due: Fixture.date(2027, 1, 8, 15))])
        #expect(start.promisesToRemind(at: Fixture.date(2027, 1, 7, 14), calendar: calendar).isEmpty)
        let due = start.promisesToRemind(at: Fixture.date(2027, 1, 7, 15), calendar: calendar)
        #expect(due.map(\.id) == ["1"])
        let reminded = start.markingReminded(due.map(\.id))
        #expect(reminded.promisesToRemind(at: Fixture.date(2027, 1, 7, 16), calendar: calendar).isEmpty)
        #expect(reminded.pressingPromises(at: Fixture.date(2027, 1, 7, 16), calendar: calendar).count == 1)
    }

    @Test func remindsShortlyBeforeWhenPromisedForTheSameDay() {
        let sent = Fixture.date(2027, 1, 4, 10)
        let library = library([promise(due: Fixture.date(2027, 1, 4, 17), sentAt: sent)])
        #expect(library.promisesToRemind(at: Fixture.date(2027, 1, 4, 14, 59), calendar: calendar).isEmpty)
        #expect(library.promisesToRemind(at: Fixture.date(2027, 1, 4, 15), calendar: calendar).count == 1)
    }

    @Test func dayWithoutATimeLastsUntilTheEndOfThatDay() {
        let promise = promise(due: Fixture.date(2027, 1, 8), allDay: true)
        #expect(!promise.isOverdue(at: Fixture.date(2027, 1, 8, 23), calendar: calendar))
        #expect(promise.isOverdue(at: Fixture.date(2027, 1, 9), calendar: calendar))
        #expect(promise.dueText(at: Fixture.date(2027, 1, 7, 9), calendar: calendar) == "내일")
    }

    @Test func settledAndUndatedPromisesStayQuiet() {
        let late = Fixture.date(2027, 1, 20)
        let library = library([promise("1", due: Fixture.date(2027, 1, 4)), promise("2", due: nil)])
        #expect(library.pressingPromises(at: late, calendar: calendar).map(\.id) == ["1"])
        let settled = library.settlingPromise("1", as: .kept, now: late)
        #expect(settled.pressingPromises(at: late, calendar: calendar).isEmpty)
        #expect(settled.openPromises.map(\.id) == ["2"])
    }

    @Test func readsEachSentMailOnceAndGivesUpAfterThreeFailures() {
        let mail = Fixture.mail()
        #expect(ChatLibrary().needsPromiseCheck(mail))
        #expect(!ChatLibrary().recording(.found([]), for: mail, now: sentAt).needsPromiseCheck(mail))
        let once = ChatLibrary().recording(.failed, for: mail, now: sentAt)
        #expect(once.needsPromiseCheck(mail))
        let thrice = once.recording(.failed, for: mail, now: sentAt).recording(.failed, for: mail, now: sentAt)
        #expect(!thrice.needsPromiseCheck(mail))
        #expect(thrice.unreadSentCount == 1)
    }

    @Test func forgetsOldMailButNeverAnOpenPromise() {
        let now = Fixture.date(2027, 1, 20)
        let start = library([promise("1", due: nil), promise("2", due: nil), promise("3", due: nil)])
            .settlingPromise("2", as: .dismissed, now: sentAt).settlingPromise("3", as: .kept, now: now)
        let other = MailMessage(id: "9", sender: "김", subject: "", receivedAt: now, body: "")
        let later = start.recording(.found([]), for: other, now: now)
        #expect(later.promises.map(\.id) == ["1", "3"])
        #expect(later.sentLog.map(\.id) == ["9"])
    }

    @Test func briefingAndReminderNameThePromise() {
        let now = Fixture.date(2027, 1, 7, 9)
        let library = library([
            promise("1", due: Fixture.date(2027, 1, 7, 17)), promise("2", due: Fixture.date(2027, 1, 6), allDay: true),
            promise("3", due: Fixture.date(2027, 1, 15)),
        ])
        #expect(library.briefing(at: now, calendar: calendar) == nil)
        #expect(library.briefing(at: now, calendar: calendar, includesPromises: true)?.body == "지킬 약속: 약속2(기한 지남), 약속1(오늘 오후 5:00)")
        let one = Announcement(reminding: [library.promises[0]], at: now, calendar: calendar)
        #expect(one == Announcement(title: "지킬 약속: 약속1", body: "오늘 오후 5:00까지 · 김"))
    }

    @Test func survivesSavingAndOpensOlderFiles() throws {
        let library = library([promise(due: Fixture.date(2027, 1, 8))])
        #expect(try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library)) == library)
        let old = try JSONDecoder().decode(ChatLibrary.self, from: Data(#"{"projects":[],"chats":[]}"#.utf8))
        #expect(old.promises.isEmpty && old.sentLog.isEmpty)
    }
}
