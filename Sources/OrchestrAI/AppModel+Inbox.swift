import AppKit
import IOKit.ps
import OrchestrAICore

/// Summarizes new mail into the inbox, either on request or while nobody uses the Mac.
extension AppModel {
    private static let tick: Duration = .seconds(60)

    var isBusy: Bool { activity != nil || mailTask != nil }
    /// Uses the observed clock, so that the count also drops when an event passes.
    var waitingMail: [InboxItem] { library.inbox.filter { $0.needsDecision(at: clock, calendar: calendar) } }
    var waitingCount: Int { waitingMail.count }

    func finishMail(_ id: String) { commit(library.finishingMail(id)) }

    /// Runs for as long as the app does.
    func startAutomation() {
        Task {
            while !Task.isCancelled {
                clock = .now
                if isAutomatic, AutomationRule.isDue(lastCheck: lastMailCheck, now: .now), MacConditions.now.allowWork {
                    processMail(while: { self.isAutomatic && MacConditions.now.allowWork })
                }
                do { try await Task.sleep(for: Self.tick) } catch { return }
            }
        }
    }

    func processMailNow() { processMail(while: { true }) }
    func stopMail() { mailTask?.cancel() }

    private func processMail(while mayContinue: @escaping @MainActor () -> Bool) {
        guard mailTask == nil, activity == nil else { return }
        mailProblem = nil
        mailStatus = "메일을 읽는 중…"
        mailTask = Task {
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "메일 정리")
            defer {
                ProcessInfo.processInfo.endActivity(awake)
                mailTask = nil
                mailStatus = nil
            }
            do {
                // Stays due when it was interrupted, so that the rest follows at the next chance.
                if try await summarizeNewMail(while: mayContinue) { lastMailCheck = .now }
            } catch {
                guard !Task.isCancelled else { return }
                lastMailCheck = .now
                mailProblem = error.localizedDescription
            }
        }
    }

    /// Goes one mail at a time and keeps each result, so that stopping loses nothing. Returns false when stopped early.
    private func summarizeNewMail(while mayContinue: @MainActor () -> Bool) async throws -> Bool {
        let batch = try await mailService.recentMessages()
        try Task.checkCancellation()
        let mails = batch.messages.filter(library.needsSummary)
        let digester = MailDigester(model: engine, calendar: calendar)
        for (index, mail) in mails.enumerated() {
            guard mayContinue() else { return false }
            mailStatus = "새 메일 정리 중… \(index + 1)/\(mails.count)"
            let items = try await digester.digest([mail], reusing: library.digestedMail, now: .now) { _ in }
            // A stopped model may return half an answer, which must not be kept as a failed summary.
            try Task.checkCancellation()
            commit(library.receiving(items, now: .now))
        }
        return true
    }
}

extension MacConditions {
    private static let mailApp = "com.apple.mail"

    var allowWork: Bool { AutomationRule.allowsWork(self) }

    @MainActor static var now: MacConditions {
        let process = ProcessInfo.processInfo
        // All bits set means any kind of input.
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
