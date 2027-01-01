import Foundation
@testable import OrchestrAICore

enum Fixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func digestItem(
        _ id: String, _ status: MailDigestItem.Status = .high, event: EventProposal? = nil, subject: String = "제목",
        summary: String = "요약", version: Int? = MailDigester.version, receivedAt: Date = date(2027, 1, 2),
        sender: String = "a@example.com"
    ) -> MailDigestItem {
        MailDigestItem(
            id: id, sender: sender, subject: subject, receivedAt: receivedAt, status: status, summary: summary,
            action: nil, event: event, version: version)
    }

    static func mail(id: String = "1", subject: String = "제목", body: String = "본문") -> MailMessage {
        MailMessage(id: id, sender: "sender@example.com", subject: subject, receivedAt: date(2027, 1, 2), body: body)
    }
}

/// 정해 둔 답을 순서대로 돌려주고, 받은 프롬프트를 기록한다.
actor ScriptedModel: LanguageModel {
    private var responses: [Result<String, ScriptedError>]
    private(set) var prompts: [String] = []

    init(_ responses: [Result<String, ScriptedError>]) {
        self.responses = responses
    }

    func respond(
        instructions: String, prompt: String, maxTokens: Int, onText: @Sendable (String) async -> Void
    ) async throws -> String {
        prompts.append(prompt)
        guard !responses.isEmpty else { throw ScriptedError.exhausted }
        let response = try responses.removeFirst().get()
        await onText(String(response.prefix(response.count / 2)))
        await onText(response)
        return response
    }
}

enum ScriptedError: Error { case exhausted, failed }
