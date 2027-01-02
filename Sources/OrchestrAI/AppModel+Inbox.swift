import AppKit
import IOKit.ps
import OrchestrAICore

/// 새 메일을 요약해 승인함에 넣는다. 사용자가 요청하거나 아무도 Mac을 쓰지 않을 때 실행한다.
extension AppModel {
    private static let tick: Duration = .seconds(60)

    /// 화면이 지켜보는 시계를 쓰므로, 일정이 지나가도 개수가 줄어든다.
    var waitingMail: [InboxItem] { library.waitingMail(at: clock, calendar: calendar) }
    /// 사용자가 지금 봐야 하는 메일, 약속, 페이지 변화의 수.
    var waitingCount: Int { waitingMail.count + pressingPromises.count + library.unseenWatches.count }

    func finishMail(_ id: String) { commit(library.finishingMail(id)) }

    func ignoreMail(_ mail: MailDigestItem) {
        guard !isSaving(EventLocation(inboxMailID: mail.id)) else { return }
        commit(library.ignoringMail(mail, now: .now, calendar: calendar))
    }

    func learnHandled(_ mail: MailDigestItem) { commit(library.learning(from: mail, isHandled: true, now: .now)) }
    func forgetSender(_ sender: String) { commit(library.forgettingSender(sender)) }

    /// 앱이 켜져 있는 동안 계속 돈다.
    func startAutomation() {
        Task {
            while !Task.isCancelled {
                clock = .now
                readCalendar()
                await readReminders()
                refreshDuePlugins()
                refreshDueDocuments()
                checkDueWatches()
                checkDueDocker()
                await remindPromises()
                await checkHealth()
                if isBriefingDue {
                    await showBriefing()
                } else if isAutomatic, AutomationRule.isDue(lastCheck: lastMailCheck, now: .now), MacConditions.now.allowWork {
                    processMail(announcesUrgent: alerts.alertsUrgentMail, while: { self.isAutomatic && MacConditions.now.allowWork })
                }
                checkDueFiles()
                judgeWatches()
                judgeContainers()
                makeDueReport()
                do { try await Task.sleep(for: Self.tick) } catch { return }
            }
        }
    }

    func processMailNow() { processMail(announcesUrgent: false, while: { true }) }
    func stopMail() { mailTask?.cancel() }

    func processMail(announcesUrgent: Bool, while mayContinue: @escaping @MainActor () -> Bool) {
        guard !isModelBusy else { return }
        mailProblem = nil
        mailStatus = "메일을 읽는 중…"
        let knownUrgent = Set(library.urgentMail(at: .now, calendar: calendar).map(\.id))
        mailTask = Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "메일 정리")
            defer {
                ProcessInfo.processInfo.endActivity(awake)
                mailTask = nil
                mailStatus = nil
            }
            do {
                // 중단되면 확인 시각을 남기지 않아, 다음 기회에 나머지를 이어서 처리한다.
                if try await summarizeNewMail(while: mayContinue), try await findPromises(while: mayContinue) {
                    lastMailCheck = .now
                }
            } catch {
                if !Task.isCancelled {
                    lastMailCheck = .now
                    mailProblem = error.localizedDescription
                }
            }
            // 중단된 뒤에도 알린다. 다음 차례에는 이 메일을 이미 아는 것으로 여기기 때문이다.
            if announcesUrgent { await announceUrgentMail(except: knownUrgent) }
        }
    }

    /// 한 통씩 처리하고 결과를 바로 저장하므로, 멈춰도 잃는 것이 없다. 도중에 멈추면 false를 돌려준다.
    private func summarizeNewMail(while mayContinue: @MainActor () -> Bool) async throws -> Bool {
        let batch = try await mailService.messages(from: .received)
        try Task.checkCancellation()
        let mails = batch.messages.filter(library.needsSummary)
        let digester = MailDigester(model: engine, calendar: calendar)
        for (index, mail) in mails.enumerated() {
            guard mayContinue() else { return false }
            mailStatus = "새 메일 정리 중… \(index + 1)/\(mails.count)"
            let items = try await digester.digest([mail], reusing: library.digestedMail, now: .now) { _ in }
            // 중단된 모델은 쓰다 만 답을 돌려줄 수 있으며, 이를 실패한 요약으로 저장하면 안 된다.
            try Task.checkCancellation()
            commit(library.receiving(items, now: .now))
        }
        return true
    }
}

extension MacConditions {
    private static let mailApp = "com.apple.mail"

    var allowWork: Bool { AutomationRule.allowsWork(self) }

    var allowIdleWork: Bool { AutomationRule.allowsIdleWork(self) }

    @MainActor static var now: MacConditions {
        let process = ProcessInfo.processInfo
        // 모든 비트를 켜면 입력의 종류를 가리지 않는다는 뜻이다.
        let idle = CGEventType(rawValue: ~0).map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        }
        return MacConditions(
            isOnPower: isOnPower,
            idleSeconds: idle ?? 0,
            isMailOpen: !NSRunningApplication.runningApplications(withBundleIdentifier: mailApp).isEmpty,
            isStrained: process.isLowPowerModeEnabled || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }

    private static var isOnPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return source as String == kIOPMACPowerKey
    }
}
