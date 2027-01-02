import Foundation
import OrchestrAICore

/// 앱에서 Docker에 연결할 수 있는 유일한 부분. 상태와 로그를 읽어 돌려주기만 한다.
final class DockerReaderService: NSObject, DockerReading, NSXPCListenerDelegate, Sendable {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: DockerReading.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func readDocker(since: TimeInterval, reply: @escaping @Sendable (Data?, String?) -> Void) {
        do {
            let snapshot = try DockerClient(sockets: DockerClient.standardSockets).snapshot(since: since)
            reply(try JSONEncoder().encode(snapshot), nil)
        } catch {
            reply(nil, error.localizedDescription)
        }
    }
}

let service = DockerReaderService()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
