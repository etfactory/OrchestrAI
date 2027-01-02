import Foundation
import OrchestrAICore

/// 고른 저장소의 커밋 기록으로 작업 리포트를 만든다.
extension AppModel {
    func addRepository(_ folder: URL) async {
        do {
            _ = try await Self.commits(in: folder, during: DateInterval(start: .now, duration: 0))
            try repositories.choose(folder, for: UUID().uuidString)
        } catch CaptureFolderError.taken {
            notice = "이미 추가한 저장소입니다."
        } catch {
            notice = error.localizedDescription
        }
    }

    func setAutomaticReports(_ isOn: Bool) {
        alerts.makesReports = isOn
        // 켠 날에는 직접 만들 수 있으므로 다음 날부터 저절로 만든다.
        if isOn { alerts.lastReport = .now }
    }

    func makeReport(_ period: WorkPeriod) { makeReport(period) { true } }
    func stopReport() { reportTask?.cancel() }

    /// 하루에 한 번, Mac을 쓰지 않을 때 어제나 지난주의 리포트를 만든다.
    func makeDueReport() {
        guard alerts.makesReports, MacConditions.now.allowIdleWork,
            alerts.lastReport.map({ !calendar.isDateInToday($0) }) ?? true
        else { return }
        makeReport(.automatic(at: .now, calendar: calendar), isAutomatic: true) { MacConditions.now.allowIdleWork }
    }

    /// 메일이나 파일처럼 채팅 요청이 오면 양보한다. 저절로 만들다 멈추면 다음에 쉴 때 다시 만든다.
    private func makeReport(_ period: WorkPeriod, isAutomatic: Bool = false, while mayContinue: @escaping @MainActor () -> Bool) {
        guard !isModelBusy, !repositories.ids.isEmpty else { return }
        reportProblem = nil
        reportStatus = "작업 리포트를 쓰는 중…"
        reportTask = Task {
            let isDone = await writeReport(period, isAutomatic: isAutomatic, while: mayContinue)
            if isDone, isAutomatic { alerts.lastReport = .now }
            if !isDone, !isAutomatic { reportProblem = "리포트를 만들다 멈췄습니다." }
            reportTask = nil
            reportStatus = nil
        }
    }

    /// 도중에 멈추면 false.
    private func writeReport(_ period: WorkPeriod, isAutomatic: Bool, while mayContinue: @MainActor () -> Bool) async -> Bool {
        let interval = period.interval(at: .now, calendar: calendar)
        var (works, problems) = await readRepositories(during: interval)
        let reporter = WorkReporter(model: engine)
        for (index, work) in works.enumerated() {
            guard !Task.isCancelled, mayContinue() else { return false }
            do {
                works[index] = try await reporter.summarize(work)
            } catch {
                // 설명이 없어도 커밋 목록은 보여 줄 수 있다.
                problems.append("\(work.name)의 설명을 쓰지 못했습니다. \(error.localizedDescription)")
            }
        }
        guard !Task.isCancelled else { return false }
        if works.isEmpty, problems.isEmpty {
            if !isAutomatic { reportProblem = "\(period.title)에는 커밋이 없습니다." }
            return true
        }
        let updated = library.adding(WorkReport(period: period, interval: interval, repositories: works, problems: problems))
        if updated == library {
            reportProblem = (["예전에 만든 온전한 리포트를 그대로 두었습니다."] + problems).joined(separator: "\n")
        } else {
            commit(updated)
        }
        return true
    }

    private func readRepositories(during interval: DateInterval) async -> (works: [RepositoryWork], problems: [String]) {
        var works: [RepositoryWork] = []
        var problems: [String] = []
        for id in repositories.ids where !Task.isCancelled {
            let name = repositoryName(id)
            do {
                let commits = try await repositories.use(id) { try await Self.commits(in: $0, during: interval) }
                if !commits.isEmpty { works.append(RepositoryWork(name: name, commits: commits)) }
            } catch is CaptureFolderError {
                problems.append("\(name): 폴더를 열 수 없습니다. 저장소를 다시 추가해 주세요.")
            } catch {
                problems.append("\(name): \(error.localizedDescription)")
            }
        }
        return (works.sorted { $0.commits.count > $1.commits.count }, problems)
    }

    func repositoryName(_ id: String) -> String {
        repositories.paths[id].map { URL(filePath: $0).lastPathComponent } ?? "찾을 수 없는 저장소"
    }

    /// git을 기다리는 동안 화면이 멈추지 않게 한다.
    @concurrent
    private static func commits(in folder: URL, during interval: DateInterval) async throws -> [Commit] {
        try await GitLog(folder: folder).commits(in: interval)
    }
}
