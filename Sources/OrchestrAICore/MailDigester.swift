import Foundation

/// Summarizes mail one message at a time. Its output is only ever displayed,
/// so text inside a mail cannot trigger an action.
public struct MailDigester: Sendable {
    private struct Payload: Decodable {
        let importance: String
        let summary: String
        let action: String?
    }

    private static let maxTokens = 250
    /// What the model sometimes writes when there is nothing to do.
    private static let emptyActions = ["null", "없음"]
    private let model: any LanguageModel

    public init(model: any LanguageModel) {
        self.model = model
    }

    public func digest(
        _ mails: [MailMessage],
        onProgress: @Sendable (Int) async -> Void
    ) async throws -> [MailDigestItem] {
        var items: [MailDigestItem] = []
        for mail in mails {
            try Task.checkCancellation()
            let output = try await model.respond(
                instructions: Prompts.mailInstructions, prompt: Prompts.mail(mail), maxTokens: Self.maxTokens)
            items.append(item(for: mail, output: output))
            await onProgress(items.count)
        }
        return items.sorted {
            ($0.status.rank, $1.receivedAt) < ($1.status.rank, $0.receivedAt)
        }
    }

    private func item(for mail: MailMessage, output: String) -> MailDigestItem {
        guard let payload = try? JSONExtractor.decode(Payload.self, from: output),
            let summary = payload.summary.nonBlank
        else {
            return MailDigestItem(
                mail: mail, status: .failed, summary: "요약하지 못했습니다. 메일을 직접 확인해 주세요.", action: nil)
        }
        let status = ["high": .high, "low": .low][payload.importance] ?? MailDigestItem.Status.normal
        let action = payload.action?.nonBlank.flatMap { Self.emptyActions.contains($0) ? nil : $0 }
        return MailDigestItem(mail: mail, status: status, summary: summary, action: action)
    }
}

extension MailDigestItem.Status {
    var rank: Int {
        switch self {
        case .high: 0
        case .failed: 1
        case .normal: 2
        case .low: 3
        }
    }
}
