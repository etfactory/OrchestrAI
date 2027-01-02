import Foundation
import OrchestrAICore

enum DockerClientError: LocalizedError {
    case notRunning, noConnection(Int32), failed(Int), unreadable

    var errorDescription: String? {
        switch self {
        case .notRunning: "Docker가 꺼져 있습니다."
        case .noConnection(let code): "Docker에 연결하지 못했습니다(\(String(cString: strerror(code))))."
        case .failed(let status): "Docker가 오류를 돌려주었습니다(\(status))."
        case .unreadable: "Docker의 답을 읽지 못했습니다."
        }
    }
}

/// Docker에 조회만 요청한다. Docker에는 읽기만 허용하는 권한이 없으므로, GET 말고는 보내는 코드를 두지 않는다.
struct DockerClient {
    private static let maxContainers = 30
    private static let maxLogLines = 300
    private static let maxReplySize = 4_000_000
    private static let timeout = 10
    private static let maxDuration: TimeInterval = 60

    /// Docker Desktop과 Colima. 샌드박스도 이 두 곳만 연결을 허용한다.
    static var standardSockets: [String] {
        // 샌드박스 안에서는 홈 폴더가 앱 전용 폴더로 보여 실제 위치를 따로 묻는다.
        guard let home = getpwuid(getuid())?.pointee.pw_dir.map({ String(cString: $0) }) else { return [] }
        return ["\(home)/.docker/run/docker.sock", "\(home)/.colima/default/docker.sock"]
    }

    let sockets: [String]

    func snapshot(since: TimeInterval) throws -> DockerSnapshot {
        let deadline = Date.now + Self.maxDuration
        var containers: [ContainerStatus] = []
        var logs: [String: String] = [:]
        var problems: [String] = []
        var failures: [any Error] = []
        for socket in sockets {
            do {
                for id in try DockerReply.ids(in: get("/containers/json?all=1", from: socket)).prefix(Self.maxContainers) {
                    guard Date.now < deadline else {
                        problems.append("Docker가 느려 일부 컨테이너는 확인하지 못했습니다.")
                        break
                    }
                    do {
                        let (status, isTerminal) = try DockerReply.status(in: get("/containers/\(id)/json", from: socket))
                        containers.append(status)
                        guard since > 0 else { continue }
                        do {
                            logs[id] = try log(of: id, isTerminal: isTerminal, since: since, from: socket)
                        } catch {
                            problems.append("\(status.name)의 로그를 읽지 못했습니다. \(error.localizedDescription)")
                        }
                    } catch DockerClientError.failed(404) {
                        // 그사이 지워진 컨테이너는 건너뛴다.
                    } catch {
                        problems.append("컨테이너 하나를 확인하지 못했습니다. \(error.localizedDescription)")
                    }
                }
            } catch {
                failures.append(error)
            }
        }
        // 쓰지 않는 쪽이 꺼져 있는 것은 문제가 아니다.
        let unexpected = failures.filter { if case DockerClientError.notRunning = $0 { false } else { true } }
        if failures.count == sockets.count, let failure = unexpected.first { throw failure }
        return DockerSnapshot(
            containers: containers, logs: logs, problems: problems + unexpected.map(\.localizedDescription),
            isDockerRunning: failures.count < sockets.count)
    }

    private func log(of id: String, isTerminal: Bool, since: TimeInterval, from socket: String) throws -> String {
        let path = "/containers/\(id)/logs?stdout=1&stderr=1&tail=\(Self.maxLogLines)&since=\(Int(since))"
        return DockerReply.log(in: try get(path, from: socket), isTerminal: isTerminal)
    }

    /// HTTP/1.0으로 물으면 답을 다 보낸 뒤 연결을 끊어, 길이를 따로 셀 필요가 없다.
    private func get(_ path: String, from socketPath: String) throws -> Data {
        let connection = try connect(to: socketPath)
        defer { close(connection) }
        try send("GET \(path) HTTP/1.0\r\nHost: docker\r\n\r\n", to: connection)
        let reply = try receive(from: connection)
        guard let end = reply.firstRange(of: Data("\r\n\r\n".utf8)),
            let status = String(decoding: reply[..<end.lowerBound], as: UTF8.self).split(separator: " ").dropFirst().first.flatMap({ Int($0) })
        else { throw DockerClientError.unreadable }
        guard status == 200 else { throw DockerClientError.failed(status) }
        return Data(reply[end.upperBound...])
    }

    private func connect(to path: String) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw DockerClientError.notRunning }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }

        let connection = socket(AF_UNIX, SOCK_STREAM, 0)
        guard connection >= 0 else { throw DockerClientError.noConnection(errno) }
        var limit = timeval(tv_sec: Self.timeout, tv_usec: 0)
        var isOn: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(connection, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        // Docker가 먼저 끊어도 도우미가 꺼지지 않게 한다.
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(connection, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            close(connection)
            // 통로가 없거나, 있어도 받는 쪽이 없으면 꺼진 것이다.
            throw [ENOENT, ECONNREFUSED].contains(code) ? DockerClientError.notRunning : .noConnection(code)
        }
        return connection
    }

    private func send(_ request: String, to connection: Int32) throws {
        var rest = Array(request.utf8)[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { write(connection, $0.baseAddress, $0.count) }
            guard count > 0 else { throw DockerClientError.unreadable }
            rest = rest.dropFirst(count)
        }
    }

    private func receive(from connection: Int32) throws -> Data {
        var reply = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(connection, &buffer, buffer.count)
            guard count >= 0, reply.count + count <= Self.maxReplySize else { throw DockerClientError.unreadable }
            if count == 0 { return reply }
            reply.append(contentsOf: buffer[..<count])
        }
    }
}
