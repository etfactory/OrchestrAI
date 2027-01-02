import Foundation

/// 앱이 Docker 도우미와 대화하는 방법. 조회만 할 수 있고, 컨테이너를 고르거나 명령을 넘길 자리는 없다.
@objc public protocol DockerReading {
    /// `since`보다 뒤의 로그와 모든 컨테이너의 상태를 `DockerSnapshot` JSON으로 답한다. 0이면 로그는 읽지 않는다.
    func readDocker(since: TimeInterval, reply: @escaping @Sendable (Data?, String?) -> Void)
}

public enum DockerReader {
    public static let serviceName = "local.orchestrai.app.DockerReader"
}

public struct ContainerStatus: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let image: String
    /// running, exited, restarting 같은 Docker의 말.
    public let state: String
    let exitCode: Int
    let isOutOfMemory: Bool
    let restartCount: Int
    let health: String?
    let finishedAt: Date?

    public var isRunning: Bool { state == "running" }
    public var isHealthy: Bool { health != "unhealthy" && state != "restarting" && state != "dead" }

    public var stateText: String {
        switch state {
        case "running": health == "unhealthy" ? "실행 중, 상태 검사 실패" : "실행 중"
        case "restarting": "다시 시작하는 중"
        case "paused": "일시 정지"
        case "exited", "dead": "꺼짐(종료 코드 \(exitCode))"
        default: state
        }
    }
}

public struct DockerSnapshot: Codable, Equatable, Sendable {
    public let containers: [ContainerStatus]
    /// 컨테이너 번호별 새 로그.
    let logs: [String: String]
    /// 일부를 읽지 못한 이유.
    public let problems: [String]
    /// Docker가 꺼져 있으면 false.
    public let isDockerRunning: Bool

    public init(containers: [ContainerStatus], logs: [String: String], problems: [String] = [], isDockerRunning: Bool = true) {
        self.containers = containers
        self.logs = logs
        self.problems = problems
        self.isDockerRunning = isDockerRunning
    }
}

/// Docker가 보낸 답에서 필요한 것만 꺼낸다. 환경 변수처럼 비밀이 들 수 있는 항목은 읽지 않는다.
public enum DockerReply {
    private struct Listed: Decodable {
        let Id: String
        let State: String
    }

    private struct Inspected: Decodable {
        struct State: Decodable {
            struct Health: Decodable { let Status: String }
            let Status: String
            let ExitCode: Int
            let OOMKilled: Bool?
            let FinishedAt: String?
            let Health: Health?
        }
        struct Config: Decodable {
            let Image: String?
            let Tty: Bool?
        }
        let Id: String
        let Name: String
        let RestartCount: Int?
        let State: State
        let Config: Config
    }

    private static let maxNameLength = 80
    private static let frameHeaderSize = 8

    /// 컨테이너 번호. 실행 중인 것이 앞에 온다.
    public static func ids(in json: Data) throws -> [String] {
        let listed = try JSONDecoder().decode([Listed].self, from: json)
            // 번호를 주소에 넣으므로 Docker가 보낸 것이라도 모양을 확인한다.
            .filter { $0.Id.wholeMatch(of: /[0-9a-f]{12,64}/) != nil }
        return (listed.filter { $0.State != "exited" } + listed.filter { $0.State == "exited" }).map(\.Id)
    }

    public static func status(in json: Data) throws -> (status: ContainerStatus, isTerminal: Bool) {
        let item = try JSONDecoder().decode(Inspected.self, from: json)
        let status = ContainerStatus(
            id: item.Id, name: String(item.Name.drop { $0 == "/" }).singleLine(maxLength: maxNameLength),
            image: (item.Config.Image ?? "").singleLine(maxLength: maxNameLength), state: item.State.Status,
            exitCode: item.State.ExitCode, isOutOfMemory: item.State.OOMKilled ?? false, restartCount: item.RestartCount ?? 0,
            health: item.State.Health?.Status, finishedAt: item.State.FinishedAt.flatMap(date))
        return (status, item.Config.Tty ?? false)
    }

    /// 터미널이 아닌 컨테이너의 로그는 앞에 길이를 적은 조각으로 나뉘어 온다.
    public static func log(in data: Data, isTerminal: Bool) -> String {
        guard !isTerminal else { return String(decoding: data, as: UTF8.self) }
        var text = Data()
        var rest = data[...]
        while rest.count >= frameHeaderSize {
            let size = rest.dropFirst(4).prefix(4).reduce(0) { $0 << 8 | Int($1) }
            text += rest.dropFirst(frameHeaderSize).prefix(size)
            rest = rest.dropFirst(frameHeaderSize + size)
        }
        return String(decoding: text, as: UTF8.self)
    }

    /// 한 번도 끝난 적이 없으면 1년 1월 1일로 온다.
    private static func date(_ text: String) -> Date? {
        guard !text.hasPrefix("0001") else { return nil }
        // 나노초까지 적혀 있어 초까지만 읽는다.
        return try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601)
    }
}

/// 컨테이너에 생긴 문제.
public struct ContainerAlert: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case stopped, outOfMemory, restarting, unhealthy, errors }

    public struct Diagnosis: Codable, Equatable, Sendable {
        public let cause: String
        public let check: String?
    }

    public let id: UUID
    public let container: String
    public let kind: Kind
    public let title: String
    /// 문제 무렵의 로그.
    public let lines: [String]
    public let date: Date
    public private(set) var diagnosis: Diagnosis?
    /// AI가 살펴보기를 마쳤는지. 설명을 쓰지 못했어도 다시 시도하지 않는다.
    public private(set) var isSettled = false
    /// AI가 살펴보지 못한 이유.
    public private(set) var failure: String?
    public private(set) var isSeen = false

    init(container: String, kind: Kind, title: String, lines: [String], date: Date) {
        id = UUID()
        self.container = container
        self.kind = kind
        self.title = title
        self.lines = lines
        self.date = date
    }

    func settled(_ diagnosis: Diagnosis?, failure: String?) -> ContainerAlert {
        var copy = self
        (copy.diagnosis, copy.failure, copy.isSettled) = (diagnosis, failure, true)
        return copy
    }

    func seen() -> ContainerAlert {
        var copy = self
        copy.isSeen = true
        return copy
    }
}

/// 지난번과 견주어 새로 생긴 문제를 찾는다. 로그가 담기므로 파일에 저장하지 않는다.
public struct DockerHistory: Equatable, Sendable {
    /// 지난번에 본 컨테이너.
    private struct Known: Equatable {
        /// 다시 시작한 횟수를 세기 시작한 값.
        var restartBase: Int
        var restartCount: Int
        var restartedAt: Date
        /// 계속 다시 시작한다고 이미 알렸는지. 안정되면 지운다.
        var isLooping = false
        var health: String?
        var finishedAt: Date?

        init(_ container: ContainerStatus, now: Date) {
            restartBase = container.restartCount
            restartCount = container.restartCount
            restartedAt = now
            health = container.health
            finishedAt = container.finishedAt
        }
    }

    private static let maxRestarts = 3
    private static let day: TimeInterval = 24 * 60 * 60
    /// 이만큼 다시 시작하지 않고 돌면 안정된 것으로 보고 횟수를 처음부터 센다.
    private static let calmPeriod: TimeInterval = 60 * 60
    /// 오류를 쏟아 내는 컨테이너 하나가 알림을 채우지 않게 한다.
    private static let errorInterval: TimeInterval = 30 * 60
    private static let maxLines = 25
    private static let maxLineLength = 300
    /// 오류 바로 앞의 몇 줄에 원인이 적힌 경우가 많다.
    private static let leadingLines = 5
    /// 사용자가 직접 멈추면 나오는 종료 코드.
    private static let ordinaryExits: Set = [0, 130, 137, 143]
    private static let errorWords = ["error", "fatal", "panic", "exception", "traceback", "critical", "오류", "실패"]

    public private(set) var checkedAt: Date?
    private var known: [String: Known] = [:]
    private var seenErrors: [String: Date] = [:]
    /// 컨테이너 이름별로 로그의 오류를 마지막으로 알린 때.
    private var lastErrorAlert: [String: Date] = [:]
    /// 알림을 쉬는 동안 생긴 오류. 로그는 다시 읽지 않으므로 여기 두었다가 나중에 알린다.
    private var waitingErrors: [String: [String]] = [:]

    public init() {}

    /// 처음에는 지금 상태를 기준으로 삼기만 한다.
    public func observing(_ snapshot: DockerSnapshot, now: Date) -> (history: DockerHistory, alerts: [ContainerAlert]) {
        var next = self
        next.seenErrors = seenErrors.filter { now.timeIntervalSince($0.value) < Self.day }
        let alerts = snapshot.containers.compactMap { next.observe($0, log: snapshot.logs[$0.id] ?? "", now: now) }
        next.checkedAt = now
        return (next, alerts)
    }

    /// 문제가 아니었던 알림 때문에 진짜 오류를 늦게 알리지 않게 한다.
    public func dismissing(_ alert: ContainerAlert) -> DockerHistory {
        var next = self
        next.lastErrorAlert[alert.container] = nil
        return next
    }

    private mutating func observe(_ container: ContainerStatus, log: String, now: Date) -> ContainerAlert? {
        let lines = Self.lines(of: log)
        let errors = newErrors(in: lines, of: container.id, now: now)
        let problem = problem(with: container, now: now)
        guard checkedAt != nil else { return nil }
        if let problem {
            return ContainerAlert(
                container: container.name, kind: problem.kind, title: problem.title, lines: lines.suffix(Self.maxLines), date: now)
        }
        let waiting = Array(((waitingErrors[container.id] ?? []) + errors).prefix(Self.maxLines))
        let isResting = lastErrorAlert[container.name].map { now.timeIntervalSince($0) < Self.errorInterval } ?? false
        waitingErrors[container.id] = isResting ? waiting : nil
        guard !isResting, !waiting.isEmpty else { return nil }
        lastErrorAlert[container.name] = now
        return ContainerAlert(container: container.name, kind: .errors, title: "로그에 오류가 생겼습니다", lines: waiting, date: now)
    }

    private mutating func problem(with container: ContainerStatus, now: Date) -> (kind: ContainerAlert.Kind, title: String)? {
        let previous = known[container.id]
        var current = previous ?? Known(container, now: now)
        defer { known[container.id] = current }
        (current.restartCount, current.health, current.finishedAt) = (container.restartCount, container.health, container.finishedAt)
        // 직접 다시 켜면 횟수가 0으로 돌아간다.
        current.restartBase = min(current.restartBase, container.restartCount)
        if let previous, previous.restartCount != container.restartCount { current.restartedAt = now }
        if container.isRunning, now.timeIntervalSince(current.restartedAt) >= Self.calmPeriod {
            (current.restartBase, current.isLooping) = (container.restartCount, false)
        }

        // 끝난 때가 지난번과 다른지로 판단한다. Docker의 시계는 Mac과 어긋날 수 있다.
        let hasFinished = container.finishedAt.map { finished in
            // 처음 보는 컨테이너는 견줄 것이 없어, 지난번에 살펴본 뒤에 끝났는지 본다.
            previous.map { $0.finishedAt != finished } ?? (finished > checkedAt ?? now)
        } ?? false
        let isRestarting = container.state == "restarting"
        if hasFinished, !container.isRunning, container.isOutOfMemory, !(isRestarting && current.isLooping) {
            current.isLooping = isRestarting
            return (.outOfMemory, "메모리가 부족해 꺼졌습니다")
        }
        if hasFinished, !container.isRunning, !isRestarting, !Self.ordinaryExits.contains(container.exitCode) {
            return (.stopped, "갑자기 꺼졌습니다(종료 코드 \(container.exitCode))")
        }
        let restarts = container.restartCount - current.restartBase
        if restarts >= Self.maxRestarts, !current.isLooping {
            current.isLooping = true
            return (.restarting, "\(restarts)번 다시 시작했습니다")
        }
        if container.health == "unhealthy", previous?.health != "unhealthy", !current.isLooping {
            return (.unhealthy, "상태 검사에 실패했습니다")
        }
        return nil
    }

    /// 하루 안에 본 적 없는 오류와 그 앞의 몇 줄.
    private mutating func newErrors(in lines: [String], of id: String, now: Date) -> [String] {
        let found = lines.indices.filter { index in
            let line = lines[index].lowercased()
            guard Self.errorWords.contains(where: line.contains) else { return false }
            // 시각이나 번호만 다른 같은 오류를 하나로 본다.
            let words = line.split(separator: " ").map { $0.contains(where: \.isNumber) ? "#" : String($0) }
            return seenErrors.updateValue(now, forKey: id + words.joined(separator: " ")) == nil
        }
        let shown = Set(found.flatMap { max(0, $0 - Self.leadingLines)...$0 })
        return shown.sorted().map { lines[$0] }
    }

    private static func lines(of log: String) -> [String] {
        log.split(whereSeparator: \.isNewline).compactMap { line in
            // 글자 색을 바꾸는 표시를 뺀다.
            String(line).replacing(/\u{1B}\[[0-9;]*[A-Za-z]/, with: "").singleLine(maxLength: maxLineLength).nonBlank
        }
    }
}

/// 로그를 보고 원인과 확인할 곳을 정리한다. 로그는 알림에만 쓰고 이후 대화에 넣지 않는다.
public struct DockerJudge: Sendable {
    public enum Verdict: Equatable, Sendable {
        case problem(ContainerAlert.Diagnosis)
        /// 오류라는 말만 들어 있는 정상 기록.
        case harmless
    }

    private struct Payload: Decodable {
        let result: String
        let cause: String?
        let check: String?
    }

    private static let maxTokens = 400
    private static let maxLength = 250
    private let model: any LanguageModel

    public init(model: any LanguageModel) { self.model = model }

    public func judge(_ alert: ContainerAlert) async throws -> Verdict {
        let output = try await model.respond(
            instructions: Prompts.containerProblem, prompt: Prompts.containerProblemRequest(alert), maxTokens: Self.maxTokens)
        try Task.checkCancellation()
        let payload = try JSONExtractor.decode(Payload.self, from: output)
        // 꺼지거나 다시 시작한 것은 로그가 멀쩡해 보여도 문제다.
        if payload.result == "harmless", alert.kind == .errors { return .harmless }
        guard let cause = payload.cause?.modelValue else { throw AgentError.unreadableResponse }
        return .problem(.init(
            cause: cause.singleLine(maxLength: Self.maxLength), check: payload.check?.modelValue?.singleLine(maxLength: Self.maxLength)))
    }
}

extension ChatLibrary {
    private static let maxContainerAlerts = 30

    /// 로그의 오류는 진짜 문제인지 살펴본 뒤에 보여 준다. 그래야 보고 있던 것이 사라지지 않는다.
    public var visibleContainerAlerts: [ContainerAlert] { containerAlerts.filter { $0.isSettled || $0.kind != .errors } }
    public var unseenContainerAlerts: [ContainerAlert] { visibleContainerAlerts.filter { !$0.isSeen } }

    public func adding(_ alerts: [ContainerAlert]) -> ChatLibrary {
        with(containerAlerts: Array((alerts + containerAlerts).prefix(Self.maxContainerAlerts)))
    }

    /// 설명을 쓰지 못했으면 `diagnosis`는 nil이다.
    public func settlingContainerAlert(
        _ id: UUID, with diagnosis: ContainerAlert.Diagnosis?, failure: String? = nil
    ) -> ChatLibrary {
        with(containerAlerts: containerAlerts.map { $0.id == id ? $0.settled(diagnosis, failure: failure) : $0 })
    }

    /// 아직 보여 주지 않은 것은 본 것으로 적지 않는다.
    public func seeingContainerAlerts() -> ChatLibrary {
        let shown = Set(visibleContainerAlerts.map(\.id))
        return with(containerAlerts: containerAlerts.map { shown.contains($0.id) ? $0.seen() : $0 })
    }
    public func removingContainerAlert(_ id: UUID) -> ChatLibrary { with(containerAlerts: containerAlerts.filter { $0.id != id }) }
}

extension Announcement {
    public init(container alert: ContainerAlert) {
        self.init(title: "Docker: \(alert.container)", body: [alert.title, alert.diagnosis?.cause].compactMap(\.self).joined(separator: "\n"))
    }
}
