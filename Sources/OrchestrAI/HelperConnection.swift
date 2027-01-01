import Foundation

/// 별도 프로세스인 도우미에게 한 번 묻고 답을 받는다.
/// 도우미가 느려도 앱이 멈추지 않고, 취소하면 기다리지 않는다.
enum HelperConnection {
    struct Failure: Error {
        let detail: String
        /// 도우미가 답하기 전에 연결이 끊겼는지.
        var isDisconnected = false
    }
    typealias Reply = @Sendable (Data?, String?) -> Void

    static func request<Helper>(
        _ service: String, interface: @Sendable () -> NSXPCInterface, as helper: Helper.Type,
        ask: @Sendable (Helper, @escaping Reply) -> Void
    ) async throws -> Data {
        // 함께 써도 안전하다. XPC 연결은 어느 스레드에서나 쓰고 끊을 수 있다.
        nonisolated(unsafe) let connection = NSXPCConnection(serviceName: service)
        connection.remoteObjectInterface = interface()
        connection.resume()
        defer { connection.invalidate() }

        do {
            return try await withTaskCancellationHandler {
                // XPC는 두 처리기 중 정확히 하나를 한 번만 부른다.
                try await withCheckedThrowingContinuation { continuation in
                    let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                        continuation.resume(throwing: Failure(detail: error.localizedDescription, isDisconnected: true))
                    }
                    guard let helper = proxy as? Helper else {
                        return continuation.resume(throwing: Failure(detail: "Helper is unavailable"))
                    }
                    ask(helper) { data, detail in
                        if let data {
                            continuation.resume(returning: data)
                        } else {
                            continuation.resume(throwing: Failure(detail: detail ?? "No reply"))
                        }
                    }
                }
            } onCancel: {
                connection.invalidate()
            }
        } catch {
            // 취소해도 읽기가 실패하므로, 도우미의 문제가 아니라 취소로 알린다.
            try Task.checkCancellation()
            throw error
        }
    }
}
