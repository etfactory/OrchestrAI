import Foundation
import OrchestrAICore

/// 컨테이너의 상태와 로그를 살펴보고 문제를 알린다. 컨테이너를 켜거나 끄지 않는다.
extension AppModel {
    private static let checkInterval: TimeInterval = 5 * 60
    static let dockerID = "docker"

    func setDockerWatching(_ isOn: Bool) async {
        alerts.watchesDocker = isOn
        dockerTask?.cancel()
        (dockerHistory, containers, dockerProblem) = (DockerHistory(), [], nil)
        guard isOn else { return }
        await checkDocker()
        // 알림을 거부해도 Docker 화면에서 볼 수 있다.
        _ = await mayNotify()
    }

    func checkDueDocker() {
        guard alerts.watchesDocker, Date.now.timeIntervalSince(lastDockerCheck ?? .distantPast) >= Self.checkInterval else { return }
        Task { await checkDocker() }
    }

    func checkDocker() async {
        guard alerts.watchesDocker, !isCheckingDocker else { return }
        isCheckingDocker = true
        defer { isCheckingDocker = false }
        let started = Date.now
        lastDockerCheck = started
        do {
            let snapshot = try await Self.readDocker(since: dockerHistory.checkedAt)
            guard alerts.watchesDocker else { return }
            guard snapshot.isDockerRunning else {
                // 다시 켜졌을 때 그동안 꺼진 컨테이너를 모두 문제로 여기지 않게 한다.
                (dockerHistory, containers, dockerProblem) = (DockerHistory(), [], "Docker가 꺼져 있습니다.")
                return
            }
            let (history, found) = dockerHistory.observing(snapshot, now: started)
            (dockerHistory, containers) = (history, snapshot.containers)
            dockerProblem = snapshot.problems.isEmpty ? nil : snapshot.problems.joined(separator: "\n")
            guard !found.isEmpty else { return }
            commit(library.adding(found))
            // 꺼진 것은 바로 알리고, 로그의 오류는 진짜 문제인지 살펴본 뒤에 알린다.
            for alert in found where alert.kind != .errors { await notifyContainer(alert) }
            judgeContainers()
        } catch {
            guard alerts.watchesDocker else { return }
            // 잠깐 읽지 못한 것일 수 있어, 다음에 견줄 기록은 남겨 둔다.
            dockerProblem = Self.helperFailure(error)
        }
    }

    /// 모델이 바쁘면 1분 뒤에 다시 시도한다.
    func judgeContainers() {
        let waiting = library.containerAlerts.filter { !$0.isSettled }.map(\.id)
        guard alerts.watchesDocker, !isModelBusy, !MacConditions.now.isStrained, !waiting.isEmpty else { return }
        dockerStatus = "컨테이너 문제를 살펴보는 중…"
        dockerTask = Task {
            let judge = DockerJudge(model: engine)
            for id in waiting where !Task.isCancelled { await judgeContainer(id, with: judge) }
            dockerTask = nil
            dockerStatus = nil
        }
    }

    private func judgeContainer(_ id: UUID, with judge: DockerJudge) async {
        guard let alert = library.containerAlerts.first(where: { $0.id == id }) else { return }
        do {
            let verdict = try await judge.judge(alert)
            guard !Task.isCancelled else { return }
            switch verdict {
            case .harmless:
                dockerHistory = dockerHistory.dismissing(alert)
                return commit(library.removingContainerAlert(id))
            case .problem(let diagnosis): commit(library.settlingContainerAlert(id, with: diagnosis))
            }
        } catch {
            // 멈춘 것이면 다음에 다시 살펴본다. 설명을 쓰지 못한 것이면 로그만 보여 준다.
            guard !Task.isCancelled else { return }
            commit(library.settlingContainerAlert(id, with: nil, failure: error.localizedDescription))
        }
        guard alert.kind == .errors, let settled = library.containerAlerts.first(where: { $0.id == id }) else { return }
        await notifyContainer(settled)
    }

    private func notifyContainer(_ alert: ContainerAlert) async {
        await notify(Announcement(container: alert), id: "\(Self.dockerID)-\(alert.id)")
    }

    private static func helperFailure(_ error: any Error) -> String {
        (error as? HelperConnection.Failure)?.detail ?? error.localizedDescription
    }

    @concurrent
    private static func readDocker(since: Date?) async throws -> DockerSnapshot {
        let reply = try await HelperConnection.request(
            DockerReader.serviceName, interface: { NSXPCInterface(with: DockerReading.self) }, as: DockerReading.self
        ) { $0.readDocker(since: since?.timeIntervalSince1970 ?? 0, reply: $1) }
        return try JSONDecoder().decode(DockerSnapshot.self, from: reply)
    }
}
