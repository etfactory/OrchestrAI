import Foundation
import OrchestrAICore

enum MailError: LocalizedError {
    case accessDenied
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Mail 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 자동화에서 OrchestrAI의 Mail을 허용해 주세요."
        case .scriptFailed(let detail): "Mail 앱에서 메일을 읽지 못했습니다. Mail 앱에 계정이 등록되어 있는지 확인해 주세요.\n\(detail)"
        }
    }
}

/// 메일 도우미에게 최근 하루 동안 받은 편지함에 온 메일을 요청한다.
struct MailService: Sendable {
    private static let notPermittedCode = "-1743"
    private static let maxErrorLength = 200

    /// 도우미는 별도 프로세스라서 Mail이 느려도 앱이 멈추지 않고, 취소하면 읽기도 끝난다.
    func recentMessages() async throws -> MailBatch {
        // 함께 써도 안전하다. XPC 연결은 어느 스레드에서나 쓰고 끊을 수 있다.
        nonisolated(unsafe) let connection = NSXPCConnection(serviceName: MailReader.serviceName)
        connection.remoteObjectInterface = NSXPCInterface(with: MailReading.self)
        connection.resume()
        defer { connection.invalidate() }

        do {
            let json = try await withTaskCancellationHandler {
                try await Self.read(over: connection)
            } onCancel: {
                connection.invalidate()
            }
            return try MailBatch(json: json)
        } catch {
            // 취소해도 읽기가 실패하므로, Mail의 문제가 아니라 취소로 알린다.
            try Task.checkCancellation()
            throw error
        }
    }

    /// XPC는 두 처리기 중 정확히 하나를 한 번만 부른다.
    private static func read(over connection: NSXPCConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                continuation.resume(throwing: failure(error.localizedDescription))
            }
            guard let reader = proxy as? MailReading else {
                return continuation.resume(throwing: failure("Mail helper is unavailable"))
            }
            reader.readRecentMail { json, detail in
                if let json {
                    continuation.resume(returning: json)
                } else {
                    continuation.resume(throwing: failure(detail ?? "No reply"))
                }
            }
        }
    }

    private static func failure(_ detail: String) -> MailError {
        detail.contains(notPermittedCode) ? .accessDenied : .scriptFailed(String(detail.prefix(maxErrorLength)))
    }
}
