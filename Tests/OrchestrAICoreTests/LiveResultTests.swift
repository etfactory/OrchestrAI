import Foundation
import Testing
@testable import OrchestrAICore

/// Collects what was shown while the work was still going on.
private actor Recorder<Value: Sendable> {
    private(set) var values: [Value] = []
    func add(_ value: Value) { values += [value] }
}

struct LiveReplyTests {
    @Test func showsReplyWhileItIsWrittenButNeverTheIntentJSON() async throws {
        let model = ScriptedModel([.success(#"{"action":"reply"}"#), .success("안녕하세요")])
        let shown = Recorder<String>()
        let intent = try await Assistant(model: model, calendar: Fixture.calendar)
            .interpret("안녕", now: .now) { await shown.add($0) }
        #expect(intent == .reply("안녕하세요"))
        #expect(await shown.values == ["안녕", "안녕하세요"])
    }
}

struct LiveDigestTests {
    private let now = Fixture.date(2027, 1, 2, 9)
    private let low = #"{"importance":"low","summary":"광고"}"#
    private let high = #"{"importance":"high","summary":"중요"}"#

    private func known(
        _ id: String, status: MailDigestItem.Status = .normal, version: Int? = MailDigester.version, event: EventProposal? = nil
    ) -> MailDigestItem {
        MailDigestItem(mail: Fixture.mail(id: id), status: status, summary: "이전 요약", action: nil, event: event, version: version)
    }

    private func digest(
        _ ids: [String], reusing known: [MailDigestItem], _ model: ScriptedModel, shown: Recorder<[String]> = Recorder()
    ) async throws -> [MailDigestItem] {
        try await MailDigester(model: model, calendar: Fixture.calendar)
            .digest(ids.map { Fixture.mail(id: $0) }, reusing: known, now: now) { await shown.add($0.map(\.id)) }
    }

    @Test func showsEachMailAsSoonAsItIsDone() async throws {
        let shown = Recorder<[String]>()
        _ = try await digest(["ad", "boss"], reusing: [], ScriptedModel([.success(low), .success(high)]), shown: shown)
        #expect(await shown.values == [["ad"], ["boss", "ad"]])
    }

    @Test func showsKnownMailFirstAndAsksModelOnlyForNewMail() async throws {
        let model = ScriptedModel([.success(high)])
        let shown = Recorder<[String]>()
        let items = try await digest(["new", "old"], reusing: [known("old")], model, shown: shown)
        #expect(await shown.values == [["old"], ["new", "old"]])
        #expect(items.map(\.summary) == ["중요", "이전 요약"])
        #expect(await model.prompts.count == 1)
    }

    @Test func ignoresKnownMailThatIsNoLongerRecent() async throws {
        #expect(try await digest(["1"], reusing: [known("1"), known("gone")], ScriptedModel([])).map(\.id) == ["1"])
    }

    @Test func summarizesAgainAfterFailureOrOlderVersion() async throws {
        let model = ScriptedModel([.success(high), .success(high)])
        let items = try await digest(["1", "2"], reusing: [known("1", status: .failed), known("2", version: nil)], model)
        #expect(items.map(\.summary) == ["중요", "중요"])
        #expect(items.allSatisfy { $0.version == MailDigester.version })
    }

    @Test func summarizesAgainWhenTheBodyCouldNotBeRead() async throws {
        let model = ScriptedModel([.success(low), .success(high)])
        let digester = MailDigester(model: model, calendar: Fixture.calendar)
        let first = try await digester.digest([Fixture.mail(body: " ")], now: now) { _ in }
        let second = try await digester.digest([Fixture.mail()], reusing: first, now: now) { _ in }
        #expect(second.map(\.summary) == ["중요"])
    }

    @Test func reusesTheLatestSummary() async throws {
        let edited = EventDraft(
            title: "고친 제목", start: Fixture.date(2027, 1, 3, 9), end: Fixture.date(2027, 1, 3, 10), isAllDay: false, location: nil)
        let latest = known("1", event: EventProposal(draft: edited, status: .pending))
        #expect(try await digest(["1"], reusing: [known("1"), latest], ScriptedModel([])) == [latest])
    }

    @Test func stopsOfferingAKnownEventOnceItIsOver() async throws {
        let past = EventDraft(
            title: "아침", start: Fixture.date(2027, 1, 2, 7), end: Fixture.date(2027, 1, 2, 8), isAllDay: false, location: nil)
        func event(_ status: EventStatus) async throws -> EventStatus? {
            let item = known("1", event: EventProposal(draft: past, status: status))
            return try await digest(["1"], reusing: [item], ScriptedModel([]))[0].event?.status
        }
        #expect(try await event(.pending) == nil)
        #expect(try await event(.saved) == .saved)
    }
}
