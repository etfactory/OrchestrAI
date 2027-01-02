import Foundation

/// 사용자가 보낸 메일에서 약속을 찾는다. 결과는 화면과 알림에만 쓰인다.
public struct PromiseFinder: Sendable {
    public enum Result: Equatable, Sendable {
        case found([Promise])
        case failed
    }

    private struct Payload: Decodable {
        struct Item: Decodable {
            let title: String?
            let date: String?
            let time: String?
        }
        let promises: [Item]
    }

    private static let maxTokens = 300
    private static let maxTitleLength = 100
    private static let maxPromises = 5
    private let model: any LanguageModel
    private let calendar: Calendar

    public init(model: any LanguageModel, calendar: Calendar) {
        self.model = model
        self.calendar = calendar
    }

    public func find(in mail: MailMessage) async throws -> Result {
        guard let text = mail.body.withoutQuotedMail.nonBlank else { return .found([]) }
        let output = try await model.respond(
            instructions: Prompts.promises, prompt: Prompts.sentMail(mail, text: text, calendar: calendar),
            maxTokens: Self.maxTokens)
        guard let payload = try? JSONExtractor.decode(Payload.self, from: output) else { return .failed }
        let promises = payload.promises.prefix(Self.maxPromises).enumerated().compactMap { index, item in
            promise(from: item, id: "\(mail.id)-\(index)", mail: mail)
        }
        return .found(promises)
    }

    private func promise(from item: Payload.Item, id: String, mail: MailMessage) -> Promise? {
        guard let title = item.title?.modelValue?.singleLine(maxLength: Self.maxTitleLength).nonBlank else { return nil }
        // 기한을 알 수 없으면 비워 두고 약속은 남긴다.
        let draft = EventParser(calendar: calendar).due(date: item.date, time: item.time, after: mail.receivedAt)
        return Promise(
            id: id, title: title, due: draft?.start, isAllDay: draft?.isAllDay ?? true,
            recipient: mail.sender.singleLine(maxLength: Self.maxTitleLength),
            subject: mail.subject.singleLine(maxLength: Self.maxTitleLength), sentAt: mail.receivedAt)
    }
}
