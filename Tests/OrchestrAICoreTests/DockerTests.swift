import Foundation
import Testing

@testable import OrchestrAICore

struct DockerTests {
    private static let id = String(repeating: "a", count: 64)
    private let start = Fixture.date(2027, 1, 2, 9)

    private func status(
        _ state: String = "running", exitCode: Int = 0, isOutOfMemory: Bool = false, restarts: Int = 0, health: String? = nil,
        finished: Date? = nil
    ) throws -> ContainerStatus {
        let health = health.map { #","Health":{"Status":"\#($0)"}"# } ?? ""
        let finished = finished?.formatted(.iso8601).replacing("Z", with: ".123456789Z") ?? "0001-01-01T00:00:00Z"
        let json = """
            {"Id":"\(Self.id)","Name":"/web","RestartCount":\(restarts),"Config":{"Image":"app:1","Tty":false,"Env":["KEY=secret"]},
            "State":{"Status":"\(state)","ExitCode":\(exitCode),"OOMKilled":\(isOutOfMemory),"FinishedAt":"\(finished)"\(health)}}
            """
        return try DockerReply.status(in: Data(json.utf8)).status
    }

    /// 1분 간격으로 차례로 살펴보았을 때 찾은 문제.
    private func alerts(_ steps: [(status: ContainerStatus, log: String)], every interval: TimeInterval = 60) -> [ContainerAlert] {
        var history = DockerHistory()
        return steps.enumerated().flatMap { index, step in
            let result = history.observing(
                DockerSnapshot(containers: [step.status], logs: [Self.id: step.log]), now: start + Double(index) * interval)
            history = result.history
            return result.alerts
        }
    }

    @Test func readsOnlyWhatIsNeeded() throws {
        let status = try status(finished: start)
        #expect(status.name == "web" && status.image == "app:1" && status.isRunning)
        #expect(status.finishedAt == start)
        #expect(try self.status().finishedAt == nil)
        #expect(!String(decoding: try JSONEncoder().encode(status), as: UTF8.self).contains("secret"))
    }

    @Test func listsRunningContainersFirstAndRejectsStrangeIDs() throws {
        let other = String(repeating: "b", count: 12)
        let json = #"[{"Id":"\#(Self.id)","State":"exited"},{"Id":"\#(other)","State":"running"},{"Id":"../x?all=1","State":"running"}]"#
        #expect(try DockerReply.ids(in: Data(json.utf8)) == [other, Self.id])
    }

    @Test func joinsLogFrames() {
        let frames = Data([1, 0, 0, 0, 0, 0, 0, 3]) + Data("ab\n".utf8) + Data([2, 0, 0, 0, 0, 0, 0, 2]) + Data("cd".utf8)
        #expect(DockerReply.log(in: frames, isTerminal: false) == "ab\ncd")
        #expect(DockerReply.log(in: frames + Data([1, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 65]), isTerminal: false) == "ab\ncdA")
        #expect(DockerReply.log(in: Data("plain".utf8), isTerminal: true) == "plain")
    }

    @Test func staysQuietOnTheFirstLook() throws {
        #expect(alerts([(try status("exited", exitCode: 1, restarts: 9, finished: start - 60), "error: old")]).isEmpty)
    }

    @Test func reportsASuddenStopOnceButNotAnOrdinaryOne() throws {
        let stopped = try status("exited", exitCode: 1, finished: start + 30)
        let found = alerts([(try status(), ""), (stopped, "cannot open config"), (stopped, "")])
        #expect(found.map(\.kind) == [.stopped] && found.first?.lines == ["cannot open config"])
        #expect(alerts([(try status(), ""), (try status("exited", exitCode: 137, finished: start + 30), "")]).isEmpty)
        let outOfMemory = try status("exited", exitCode: 137, isOutOfMemory: true, finished: start + 30)
        #expect(alerts([(try status(), ""), (outOfMemory, "")]).map(\.kind) == [.outOfMemory])
    }

    @Test func reportsRepeatedRestartsAndFailedHealthChecks() throws {
        #expect(alerts([(try status(), ""), (try status(restarts: 2), ""), (try status(restarts: 3), ""), (try status(restarts: 4), "")])
            .map(\.title) == ["3번 다시 시작했습니다"])
        let unhealthy = try status(health: "unhealthy")
        #expect(alerts([(try status(health: "healthy"), ""), (unhealthy, ""), (unhealthy, "")]).map(\.kind) == [.unhealthy])
    }

    @Test func reportsEachNewErrorOnce() throws {
        let running = try status()
        let found = alerts([(running, ""), (running, "ready\n\u{1B}[31mERROR\u{1B}[0m timeout 30ms"), (running, "ERROR timeout 99ms")], every: 3_600)
        #expect(found.map(\.lines) == [["ready", "ERROR timeout 30ms"]])
    }

    @Test func keepsErrorsFoundWhileRestingAndReportsThemLater() throws {
        let running = try status()
        let steps = [(running, ""), (running, "error a"), (running, "fatal b"), (running, ""), (running, "")]
        #expect(alerts(steps, every: 15 * 60).map(\.lines) == [["error a"], ["fatal b"]])
    }

    @Test func reportsARealErrorRightAfterAHarmlessOne() throws {
        func snapshot(_ log: String) throws -> DockerSnapshot { DockerSnapshot(containers: [try status()], logs: [Self.id: log]) }
        let first = DockerHistory().observing(try snapshot(""), now: start).history.observing(try snapshot("errors=0"), now: start + 60)
        let harmless = try #require(first.alerts.first)
        let next = first.history.dismissing(harmless).observing(try snapshot("fatal b"), now: start + 120)
        #expect(next.alerts.map(\.lines) == [["fatal b"]])
    }

    @Test func reportsACrashLoopOnceUntilItCalmsDown() throws {
        func loop(_ count: Int, at minute: Double, isOutOfMemory: Bool = false) throws -> (ContainerStatus, String) {
            (try status("restarting", exitCode: 1, isOutOfMemory: isOutOfMemory, restarts: count, finished: start + minute * 60), "")
        }
        let looping = [(try status(), ""), try loop(4, at: 4), try loop(9, at: 9), try loop(14, at: 14)]
        #expect(alerts(looping, every: 300).map(\.kind) == [.restarting])
        let outOfMemory = [(try status(), ""), try loop(1, at: 4, isOutOfMemory: true), try loop(9, at: 9, isOutOfMemory: true)]
        #expect(alerts(outOfMemory, every: 300).map(\.kind) == [.outOfMemory])
        // 한 시간 넘게 안정되었다가 다시 시작하면 또 알린다.
        let calm = (try status(restarts: 14), "")
        #expect(alerts(looping + [calm, calm, calm] + [(try status(restarts: 18), "")], every: 1_800).map(\.title)
            == ["4번 다시 시작했습니다", "4번 다시 시작했습니다"])
    }

    @Test func ignoresOldRestartsOfAContainerSeenLater() throws {
        let empty = DockerHistory().observing(DockerSnapshot(containers: [], logs: [:]), now: start).history
        let old = DockerSnapshot(containers: [try status(restarts: 9, finished: start - 600)], logs: [:])
        #expect(empty.observing(old, now: start + 60).alerts.isEmpty)
        let crashed = DockerSnapshot(containers: [try status("exited", exitCode: 1, finished: start + 30)], logs: [:])
        #expect(empty.observing(crashed, now: start + 60).alerts.map(\.kind) == [.stopped])
    }

    private func alert(_ kind: ContainerAlert.Kind) -> ContainerAlert {
        ContainerAlert(container: "web", kind: kind, title: "제목", lines: ["Error: refused"], date: start)
    }

    @Test func neverDismissesAStoppedContainerAsHarmless() async throws {
        let harmless = DockerJudge(model: ScriptedModel([.success(#"{"result":"harmless","cause":null,"check":null}"#)]))
        #expect(try await harmless.judge(alert(.errors)) == .harmless)
        let stopped = DockerJudge(model: ScriptedModel([.success(#"{"result":"harmless","cause":null,"check":null}"#)]))
        await #expect(throws: AgentError.self) { try await stopped.judge(alert(.stopped)) }
    }

    @Test func keepsAlertsInTheLibrary() throws {
        let alert = alert(.stopped)
        let library = ChatLibrary().adding([alert]).settlingContainerAlert(alert.id, with: .init(cause: "원인", check: nil))
        #expect(library.unseenContainerAlerts.first?.diagnosis?.cause == "원인")
        let unsettled = ChatLibrary().adding([self.alert(.errors)])
        #expect(unsettled.visibleContainerAlerts.isEmpty && unsettled.seeingContainerAlerts().containerAlerts.allSatisfy { !$0.isSeen })
        #expect(library.seeingContainerAlerts().unseenContainerAlerts.isEmpty)
        let saved = try JSONDecoder().decode(ChatLibrary.self, from: JSONEncoder().encode(library))
        #expect(saved.containerAlerts == library.containerAlerts)
        #expect(library.removingContainerAlert(alert.id).containerAlerts.isEmpty)
    }
}
