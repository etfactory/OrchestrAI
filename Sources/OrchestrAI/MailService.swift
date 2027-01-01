import Foundation
import OrchestrAICore

enum MailError: LocalizedError {
    case accessDenied
    case scriptFailed(String)
    case notFound

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Mail 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 자동화에서 OrchestrAI의 Mail을 허용해 주세요."
        case .notFound: "메일을 찾지 못했습니다. Mail에서 옮기거나 지웠을 수 있습니다."
        case .scriptFailed(let detail): "Mail 앱에서 메일을 읽지 못했습니다. Mail 앱에 계정이 등록되어 있는지 확인해 주세요.\n\(detail)"
        }
    }
}

/// 메일 도우미에게 최근 메일을 요청한다.
struct MailService: Sendable {
    enum Source { case received, sent, single(Int) }

    private static let notPermittedCode = "-1743"
    private static let maxErrorLength = 200

    /// 본문은 저장하지 않으므로 답장을 쓸 때 다시 읽는다.
    func message(for item: MailDigestItem) async throws -> MailMessage {
        guard let id = Int(item.id), let mail = try await messages(from: .single(id)).message(for: item) else {
            throw MailError.notFound
        }
        return mail
    }

    func messages(from source: Source) async throws -> MailBatch {
        do {
            let json = try await HelperConnection.request(
                MailReader.serviceName, interface: { NSXPCInterface(with: MailReading.self) }, as: MailReading.self
            ) { reader, reply in
                switch source {
                case .received: reader.readMail(isSent: false, reply: reply)
                case .sent: reader.readMail(isSent: true, reply: reply)
                case .single(let id): reader.readMail(id: id, reply: reply)
                }
            }
            return try MailBatch(json: json)
        } catch let failure as HelperConnection.Failure {
            throw Self.failure(failure.detail)
        }
    }

    private static func failure(_ detail: String) -> MailError {
        detail.contains(notPermittedCode) ? .accessDenied : .scriptFailed(String(detail.prefix(maxErrorLength)))
    }
}
