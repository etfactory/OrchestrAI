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

/// Asks the mail helper for the newest inbox mail of the last day.
struct MailService: Sendable {
    private static let notPermittedCode = "-1743"
    private static let maxErrorLength = 200

    /// The helper is a separate process, so a slow Mail cannot freeze the app and cancelling stops the read.
    func recentMessages() async throws -> MailBatch {
        // Safe to share: XPC connections may be used and invalidated from any thread.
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
            // Cancelling also fails the read; report it as a cancellation, not as a Mail problem.
            try Task.checkCancellation()
            throw error
        }
    }

    /// XPC calls exactly one of the two handlers, once.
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
