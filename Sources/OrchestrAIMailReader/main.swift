import Foundation
import OSAKit
import OrchestrAICore
import Synchronization

/// 앱에서 Mail과 대화할 수 있는 유일한 부분. Mail은 요청을 보낸 프로세스를 확인하므로
/// 별도 권한을 가진 도우미여야 한다. `osascript`는 -10004로 거부된다.
final class MailReaderService: NSObject, MailReading, NSXPCListenerDelegate, Sendable {
    private let activeReads = Mutex(0)

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: MailReading.self)
        connection.exportedObject = self
        // 실행 중인 스크립트는 멈출 수 없어서, 취소하면 도우미를 끝낸다. 필요하면 macOS가 다시 시작한다.
        connection.invalidationHandler = { [self] in
            if activeReads.withLock({ $0 > 0 }) { exit(0) }
        }
        connection.resume()
        return true
    }

    func readMail(isSent: Bool, reply: @escaping @Sendable (Data?, String?) -> Void) {
        run(isSent ? MailScript.sent : MailScript.received, reply: reply)
    }

    func readMail(id: Int, reply: @escaping @Sendable (Data?, String?) -> Void) {
        run(MailScript.single(id: id), reply: reply)
    }

    private func run(_ source: String, reply: @escaping @Sendable (Data?, String?) -> Void) {
        activeReads.withLock { $0 += 1 }
        // 스크립트는 메인 스레드에서 실행해야 한다.
        DispatchQueue.main.async { [self] in
            let (json, failure) = Self.runScript(source)
            activeReads.withLock { $0 -= 1 }
            reply(json, failure)
        }
    }

    private static func runScript(_ source: String) -> (Data?, String?) {
        guard let language = OSALanguage(forName: "JavaScript") else { return (nil, "JavaScript is unavailable") }
        var errorInfo: NSDictionary?
        let result = OSAScript(source: source, language: language).executeAndReturnError(&errorInfo)
        guard let json = result?.stringValue else {
            let message = errorInfo?[OSAScriptErrorMessageKey] as? String ?? "Unknown script error"
            let code = (errorInfo?[OSAScriptErrorNumberKey] as? NSNumber)?.stringValue ?? "no code"
            return (nil, "\(message) (\(code))")
        }
        return (Data(json.utf8), nil)
    }
}

let service = MailReaderService()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
