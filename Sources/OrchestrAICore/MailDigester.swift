import Foundation

/// Summarizes mail one message at a time. Its output is displayed or offered as an event draft
/// that the user must confirm, so text inside a mail cannot trigger an action.
public struct MailDigester: Sendable {
    private struct Payload: Decodable {
        let importance: String
        let summary: String
        let action: String?
        let event: EventPayload?

        private enum CodingKeys: CodingKey { case importance, summary, action, event }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            importance = try container.decode(String.self, forKey: .importance)
            summary = try container.decode(String.self, forKey: .summary)
            action = try container.decodeIfPresent(String.self, forKey: .action)
            // A malformed event must not cost the user the summary.
            event = try? container.decodeIfPresent(EventPayload.self, forKey: .event)
        }
    }

    /// Raise this when the prompt or the saved fields change, so that older summaries are written again.
    static let version = 1
    private static let maxTokens = 400
    static let maxEventTextLength = 100
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// Summarizes the mail that `known` does not cover yet.
    /// Calls `onUpdate` with every finished summary, most important first, each time there is a new one.
    public func digest(
        _ mails: [MailMessage],
        reusing known: [MailDigestItem] = [],
        now: Date,
        onUpdate: @Sendable ([MailDigestItem]) async -> Void
    ) async throws -> [MailDigestItem] {
        let reused = mails.map { reusableItem(for: $0, in: known, now: now) }
        var items = Self.sorted(reused.compactMap(\.self))
        if !items.isEmpty { await onUpdate(items) }

        for (mail, reusedItem) in zip(mails, reused) where reusedItem == nil {
            try Task.checkCancellation()
            let output = try await model.respond(
                instructions: Prompts.mailInstructions(receivedAt: mail.receivedAt, calendar: calendar),
                prompt: Prompts.mail(mail, calendar: calendar), maxTokens: Self.maxTokens)
            items = Self.sorted(items + [item(for: mail, output: output, now: now)])
            await onUpdate(items)
        }
        return items
    }

    private static func sorted(_ items: [MailDigestItem]) -> [MailDigestItem] {
        items.sorted { ($0.status.rank, $1.receivedAt) < ($1.status.rank, $0.receivedAt) }
    }

    private func reusableItem(for mail: MailMessage, in known: [MailDigestItem], now: Date) -> MailDigestItem? {
        let item = known.last {
            $0.id == mail.id && $0.receivedAt == mail.receivedAt && $0.version == Self.version && $0.status != .failed
        }
        guard let item, let event = item.event, event.status == .pending, event.draft.isOver(at: now, calendar: calendar)
        else { return item }
        return item.with(event: nil)
    }

    private func item(for mail: MailMessage, output: String, now: Date) -> MailDigestItem {
        guard let payload = try? JSONExtractor.decode(Payload.self, from: output),
            let summary = payload.summary.nonBlank
        else {
            return MailDigestItem(
                mail: mail, status: .failed, summary: "요약하지 못했습니다. 메일을 직접 확인해 주세요.", action: nil, version: Self.version)
        }
        let status = ["high": .high, "low": .low][payload.importance] ?? MailDigestItem.Status.normal
        let action = payload.action?.modelValue
        let event = payload.event.flatMap { upcomingEvent(from: $0, now: now) }
        // Mail may not have downloaded the body yet. Without a version, the next digest reads it again.
        let version = mail.body.nonBlank == nil ? nil : Self.version
        return MailDigestItem(mail: mail, status: status, summary: summary, action: action, event: event, version: version)
    }

    /// Nil when the date cannot be read or has passed. The summary still tells the user about the mail.
    private func upcomingEvent(from payload: EventPayload, now: Date) -> EventProposal? {
        guard let parsed = try? EventParser(calendar: calendar).draft(from: payload) else { return nil }
        let draft = parsed.with(
            title: parsed.title.singleLine(maxLength: Self.maxEventTextLength),
            location: parsed.location?.singleLine(maxLength: Self.maxEventTextLength))
        guard draft.isValid else { return nil }
        return draft.isOver(at: now, calendar: calendar) ? nil : EventProposal(draft: draft, status: .pending)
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
