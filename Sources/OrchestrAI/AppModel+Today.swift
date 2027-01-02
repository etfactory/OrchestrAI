import Foundation
import OrchestrAICore

/// 오늘 화면과 아침 브리핑에 들어갈 날씨, 헤드라인, 캘린더 일정.
extension AppModel {
    private static let retryDelay: Duration = .seconds(20)
    private static let maxAge: TimeInterval = 30 * 60

    private var outsideRequest: OutsideRequest { OutsideRequest(region: alerts.region, sources: alerts.newsSources) }

    /// 화면을 열 때 부른다. 방금 가져온 것이 있으면 다시 연결하지 않는다.
    func openToday() async {
        readCalendar()
        await readReminders()
        if outsideTask != nil { return await waitForOutside() }
        // 자정을 넘겼으면 방금 가져온 것도 어제의 날씨다.
        if let outsideDate, calendar.isDateInToday(outsideDate), Date.now.timeIntervalSince(outsideDate) < Self.maxAge { return }
        await refreshOutside()
    }

    func setRegion(_ region: Region?) async {
        alerts.region = region
        await refreshOutside()
    }

    func setNews(_ source: NewsSource, isOn: Bool) async {
        alerts.newsSources = NewsSource.allCases.filter { $0 == source ? isOn : alerts.newsSources.contains($0) }
        await refreshOutside()
    }

    func refreshOutside() async {
        let request = outsideRequest
        outsideTask?.cancel()
        guard !request.isEmpty else {
            (outsideTask, outside, outsideDate) = (nil, OutsideReport(), nil)
            return
        }
        outsideTask = Task {
            let report = await Self.fetch(request)
            guard !Task.isCancelled else { return }
            // 일부라도 실패했으면 시각을 남기지 않아, 다음에 화면을 열 때 다시 가져온다.
            (outsideTask, outside, outsideDate) = (nil, report, report.problems.isEmpty ? .now : nil)
        }
        await waitForOutside()
    }

    /// 기다리는 동안 새 요청이 앞의 요청을 대신하면 그것까지 기다린다.
    private func waitForOutside() async {
        while let task = outsideTask { await task.value }
    }

    /// 막 깨어난 Mac은 아직 인터넷에 연결되지 않았을 수 있어 한 번 더 해 본다.
    func refreshOutsideForBriefing() async {
        await refreshOutside()
        guard !outside.problems.isEmpty else { return }
        try? await Task.sleep(for: Self.retryDelay)
        await refreshOutside()
    }

    @concurrent
    private static func fetch(_ request: OutsideRequest) async -> OutsideReport {
        do {
            let request = try JSONEncoder().encode(request)
            let reply = try await pageHelper { $0.readOutside(request: request, reply: $1) }
            return try JSONDecoder().decode(OutsideReport.self, from: reply)
        } catch {
            return OutsideReport(problems: ["날씨와 헤드라인을 가져오지 못했습니다. \(pageFailure(error).reason)"])
        }
    }

    func readCalendar() {
        let events = calendarService.events(from: .now, days: 2, calendar: calendar)
        // 1분마다 읽으므로, 바뀌지 않았으면 화면을 다시 그리지 않는다.
        if events != calendarEvents { calendarEvents = events }
    }

    func connectCalendar() async {
        do {
            try await calendarService.requestReading()
            readCalendar()
        } catch {
            notice = error.localizedDescription
        }
    }
}
