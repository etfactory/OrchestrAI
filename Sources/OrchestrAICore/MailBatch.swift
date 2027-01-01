import Foundation

/// The mail list handed over by the mail script.
public struct MailBatch: Sendable {
    private struct Payload: Decodable {
        struct Mail: Decodable {
            let id: String
            let sender: String
            let subject: String
            let date: Date
            let body: String
        }
        let total: Int
        let mails: [Mail]
    }

    public let messages: [MailMessage]
    public let totalCount: Int

    public init(json: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        let payload = try decoder.decode(Payload.self, from: json)
        totalCount = payload.total
        messages = payload.mails.map {
            MailMessage(id: $0.id, sender: $0.sender, subject: $0.subject, receivedAt: $0.date, body: $0.body)
        }
    }
}
