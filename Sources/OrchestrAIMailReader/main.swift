import Foundation
import OSAKit
import OrchestrAICore
import Synchronization

/// The only part of the app that may talk to Mail. Mail checks the process that sends the request,
/// so this has to be a helper with its own entitlement: `osascript` is refused with -10004.
final class MailReaderService: NSObject, MailReading, NSXPCListenerDelegate, Sendable {
    private let activeReads = Mutex(0)

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: MailReading.self)
        connection.exportedObject = self
        // A running script cannot be interrupted, so a cancelled read ends the helper. macOS restarts it on demand.
        connection.invalidationHandler = { [self] in
            if activeReads.withLock({ $0 > 0 }) { exit(0) }
        }
        connection.resume()
        return true
    }

    func readRecentMail(reply: @escaping @Sendable (Data?, String?) -> Void) {
        activeReads.withLock { $0 += 1 }
        // Scripts must run on the main thread.
        DispatchQueue.main.async { [self] in
            let (json, failure) = Self.runScript()
            activeReads.withLock { $0 -= 1 }
            reply(json, failure)
        }
    }

    private static func runScript() -> (Data?, String?) {
        guard let language = OSALanguage(forName: "JavaScript") else { return (nil, "JavaScript is unavailable") }
        var errorInfo: NSDictionary?
        let result = OSAScript(source: MailScript.source, language: language).executeAndReturnError(&errorInfo)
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
