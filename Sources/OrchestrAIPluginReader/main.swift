import Foundation
import OrchestrAICore

/// 앱에서 인터넷에 연결할 수 있는 유일한 부분. 받은 설명서의 페이지와 정해진 날씨, 헤드라인을 읽어 돌려주기만 한다.
final class PluginReaderService: NSObject, PageReading, NSXPCListenerDelegate, Sendable {
    private static let maxDuration: Duration = .seconds(180)

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: PageReading.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func readPage(manifest: Data, reply: @escaping @Sendable (Data?, String?) -> Void) {
        Task { @MainActor in
            // 멈춘 페이지를 기다리는 일은 취소되지 않아 도우미를 끝낸다. 앱은 연결이 끊긴 것으로 알고,
            // 다음 요청 때 macOS가 새로 시작한다.
            let watchdog = Task {
                try await Task.sleep(for: Self.maxDuration)
                exit(EXIT_SUCCESS)
            }
            defer { watchdog.cancel() }
            do {
                // 앱에서 이미 확인했지만, 인터넷에 나가는 쪽에서 한 번 더 확인한다.
                let content = try await WebPage(manifest: PluginManifest(json: manifest)).read()
                reply(try JSONEncoder().encode(content), nil)
            } catch {
                reply(nil, error.localizedDescription)
            }
        }
    }

    func readOutside(request: Data, reply: @escaping @Sendable (Data?, String?) -> Void) {
        Task {
            do {
                let request = try JSONDecoder().decode(OutsideRequest.self, from: request)
                reply(try JSONEncoder().encode(await OutsideFetcher().fetch(request)), nil)
            } catch {
                reply(nil, error.localizedDescription)
            }
        }
    }
}

let service = PluginReaderService()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
