import Foundation

/// 메일을 한 통씩 요약한다. 결과는 화면에 보이거나 사용자가 확인해야 하는 일정 초안이 될 뿐이므로,
/// 메일 속의 글이 어떤 동작도 일으킬 수 없다.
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
            // 일정 형식이 잘못되었다고 요약까지 잃으면 안 된다.
            event = try? container.decodeIfPresent(EventPayload.self, forKey: .event)
        }
    }

    /// 프롬프트나 저장 항목을 바꾸면 이 값을 올린다. 그러면 예전 요약을 다시 쓴다.
    static let version = 1
    private static let maxTokens = 400
    static let maxEventTextLength = 100
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    /// `known`에 아직 없는 메일을 요약한다.
    /// 새 요약이 나올 때마다, 끝난 요약 전체를 중요한 순서로 `onUpdate`에 전달한다.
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
        let item = known.last { $0.isSameMail(as: mail) && $0.isReusable }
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
        // Mail이 본문을 아직 받지 못했을 수 있다. 버전을 비워 두면 다음 요약 때 다시 읽는다.
        let version = mail.body.nonBlank == nil ? nil : Self.version
        return MailDigestItem(mail: mail, status: status, summary: summary, action: action, event: event, version: version)
    }

    /// 날짜를 읽을 수 없거나 이미 지났으면 nil. 그래도 요약은 사용자에게 보인다.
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
