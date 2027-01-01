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

/// Reads the newest inbox mail of the last day from the Mail app.
///
/// macOS permission for Mail covers everything Mail can do, so reading only is a promise kept by this
/// script. Keep it constant: never build it from user, model, or mail text.
struct MailService: Sendable {
    private static let maxMessages = 20
    private static let notPermittedCode = "-1743"
    private static let maxErrorLength = 200

    private static let source = """
        const mail = Application("Mail");
        const cutoff = new Date(Date.now() - 24 * 60 * 60 * 1000);
        const recent = mail.inbox.messages.whose({ dateReceived: { _greaterThan: cutoff } });
        const dates = recent.dateReceived();
        const found = recent();
        const newest = found
            .map((message, index) => ({ message, date: dates[index] }))
            .sort((a, b) => b.date - a.date)
            .slice(0, \(maxMessages));
        const read = (get) => { try { return String(get() ?? ""); } catch { return ""; } };
        JSON.stringify({
            total: found.length,
            mails: newest.map(({ message, date }) => ({
                id: String(message.id()),
                sender: read(() => message.sender()),
                subject: read(() => message.subject()),
                date: date.toISOString(),
                body: read(() => message.content()).slice(0, \(Prompts.maxMailBodyLength)),
            })),
        });
        """

    /// Runs in a helper process, so a slow Mail cannot freeze the app and cancelling stops the read.
    func recentMessages() async throws -> MailBatch {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", Self.source]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        let (data, errorData) = await withTaskCancellationHandler {
            async let data = Self.readToEnd(output)
            async let errorData = Self.readToEnd(errors)
            return await (data, errorData)
        } onCancel: {
            process.terminate()
        }
        try Task.checkCancellation()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let detail = String(decoding: errorData, as: UTF8.self)
            throw detail.contains(Self.notPermittedCode)
                ? MailError.accessDenied : MailError.scriptFailed(String(detail.prefix(Self.maxErrorLength)))
        }
        return try MailBatch(json: data)
    }

    private static func readToEnd(_ pipe: Pipe) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: pipe.fileHandleForReading.readDataToEndOfFile())
            }
        }
    }
}
