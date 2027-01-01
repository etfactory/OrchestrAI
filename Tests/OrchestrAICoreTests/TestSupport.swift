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

    static func mail(id: String = "1", subject: String = "제목", body: String = "본문") -> MailMessage {
        MailMessage(id: id, sender: "sender@example.com", subject: subject, receivedAt: date(2027, 1, 2), body: body)
    }
}

/// Returns scripted responses in order and records the prompts it was given.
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
