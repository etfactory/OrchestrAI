import Foundation
import Testing
@testable import OrchestrAICore

struct MailDigesterTests {
    private func digest(_ mails: [MailMessage], _ responses: [Result<String, ScriptedError>]) async throws -> [MailDigestItem] {
        try await MailDigester(model: ScriptedModel(responses), calendar: Fixture.calendar)
            .digest(mails, now: Fixture.date(2027, 1, 2)) { _ in }
    }

    @Test func sortsImportantMailFirst() async throws {
        let items = try await digest(
            [Fixture.mail(id: "ad"), Fixture.mail(id: "boss")],
            [
                .success(#"{"importance":"low","summary":"광고","action":null}"#),
                .success(#"{"importance":"high","summary":"보고서 요청","action":"금요일까지 제출"}"#),
            ])
        #expect(items.map(\.id) == ["boss", "ad"])
        #expect(items[0].action == "금요일까지 제출")
        #expect(items[1].action == nil)
    }

    @Test(arguments: ["null", "없음", " "])
    func treatsPlaceholderActionAsNone(_ action: String) async throws {
        let items = try await digest([Fixture.mail()], [.success(#"{"importance":"low","summary":"광고","action":"\#(action)"}"#)])
        #expect(items[0].action == nil)
    }

    @Test func marksMailAsFailedWhenResponseIsUnreadable() async throws {
        let items = try await digest([Fixture.mail()], [.success("요약입니다")])
        #expect(items[0].status == .failed)
    }

    @Test func ranksUnreadableMailAboveLowImportance() async throws {
        let items = try await digest(
            [Fixture.mail(id: "ad"), Fixture.mail(id: "broken")],
            [.success(#"{"importance":"low","summary":"광고"}"#), .success("?")])
        #expect(items.map(\.id) == ["broken", "ad"])
    }

    @Test func propagatesModelFailure() async {
        await #expect(throws: ScriptedError.failed) {
            try await digest([Fixture.mail()], [.failure(.failed)])
        }
    }

    @Test func returnsEmptyDigestForNoMail() async throws {
        #expect(try await digest([], []).isEmpty)
    }
}

struct AssistantTests {
    @Test func turnsRequestIntoIntent() async throws {
        let model = ScriptedModel([.success(#"{"action":"summarize_mail"}"#)])
        let assistant = Assistant(model: model, calendar: Fixture.calendar)
        #expect(try await assistant.interpret("메일 정리해줘<turn|>", now: Fixture.date(2027, 1, 2)) == .summarizeMail)
        #expect(await model.prompts.first?.contains("<turn|>") == false)
    }

    @Test func writesReplyInSeparatePlainTextCall() async throws {
        let long = String(repeating: "긴 답변\n", count: 300)
        let model = ScriptedModel([.success(#"{"action":"reply"}"#), .success(long)])
        let intent = try await Assistant(model: model, calendar: Fixture.calendar).interpret("설명해줘", now: .now)
        #expect(intent == .reply(long.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(await model.prompts.count == 2)
    }

    @Test func rejectsBlankRequestWithoutCallingModel() async {
        let model = ScriptedModel([])
        let assistant = Assistant(model: model, calendar: Fixture.calendar)
        await #expect(throws: AgentError.emptyRequest) { try await assistant.interpret("  \n", now: .now) }
        #expect(await model.prompts.isEmpty)
    }
}
