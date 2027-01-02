import Foundation
import OrchestrAICore

/// 급한 메일 알림과 아침 브리핑.
extension AppModel {
    static let briefingID = "briefing"

    func setUrgentAlerts(_ isOn: Bool) async {
        alerts.alertsUrgentMail = isOn ? await mayNotify() : false
    }

    func setBriefing(_ isOn: Bool) async {
        alerts.showsBriefing = isOn ? await mayNotify() : false
        if alerts.showsBriefing { scheduleBriefing() }
    }

    func setBriefingMinute(_ minute: Int) {
        alerts.briefingMinute = minute
        scheduleBriefing()
    }

    /// 오늘 아직 오지 않은 시각이면 오늘부터, 이미 지난 시각이면 내일부터 알린다.
    private func scheduleBriefing() {
        alerts.lastBriefing = BriefingRule.initialBriefing(
            now: .now, minuteOfDay: alerts.briefingMinute, calendar: calendar)
    }

    /// 어떤 모습인지 볼 수 있도록 브리핑을 바로 보여 준다.
    func previewBriefing() async {
        guard await mayNotify() else { return }
        await openToday()
        await notify(currentBriefing ?? Announcement.nothingToReport, id: Self.briefingID)
    }

    private var currentBriefing: Announcement? {
        library.briefing(at: .now, calendar: calendar, includesPromises: alerts.tracksPromises,
            calendarEvents: calendarEvents, outside: outside)
    }

    var isBriefingDue: Bool {
        alerts.showsBriefing && BriefingRule.isDue(
            now: .now, minuteOfDay: alerts.briefingMinute, lastBriefing: alerts.lastBriefing,
            idleSeconds: MacConditions.now.idleSeconds, calendar: calendar)
    }

    /// 밤새 잠들어 있던 Mac은 아직 정리한 메일이 없으므로, 허용된 경우 메일부터 정리한다.
    func showBriefing() async {
        // 채팅 요청이 먼저다. 브리핑은 남겨 두었다가 1분 뒤에 다시 시도한다.
        guard activity == nil else { return }
        if isAutomatic, AutomationRule.allowsMorningWork(.now) {
            // 모델이 다른 일을 하는 중이면 메일을 정리할 수 없으므로 먼저 멈춘다.
            // 기다리는 동안 새로 시작한 일도 멈춘다.
            while let task = backgroundTasks.first(where: { $0 != mailTask }) {
                task.cancel()
                await task.value
            }
            processMail(
                announcesUrgent: alerts.alertsUrgentMail,
                while: { self.isAutomatic && AutomationRule.allowsMorningWork(.now) })
        }
        await refreshOutsideForBriefing()
        await mailTask?.value
        guard activity == nil else { return }
        alerts.lastBriefing = .now
        readCalendar()
        guard let briefing = currentBriefing else { return }
        await notify(briefing, id: Self.briefingID)
    }

    func announceUrgentMail(except known: Set<String>) async {
        let new = library.urgentMail(at: .now, calendar: calendar).filter { !known.contains($0.id) }
        guard let announcement = Announcement(urgent: new) else { return }
        await notify(announcement)
    }

    func notify(_ announcement: Announcement, id: String = UUID().uuidString) async {
        do {
            try await notifier.show(announcement, id: id)
        } catch {
            mailProblem = "알림을 보내지 못했습니다. \(error.localizedDescription)"
        }
    }

    func mayNotify() async -> Bool {
        do {
            if try await notifier.requestPermission() { return true }
            notice = "알림이 꺼져 있습니다. 시스템 설정 > 알림 > OrchestrAI에서 허용해 주세요."
        } catch {
            notice = "알림을 켜지 못했습니다. 시스템 설정 > 알림 > OrchestrAI를 확인해 주세요.\n\(error.localizedDescription)"
        }
        return false
    }
}
