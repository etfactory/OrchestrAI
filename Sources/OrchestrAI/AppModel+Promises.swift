import OrchestrAICore

/// 보낸 메일에서 찾은 약속.
extension AppModel {
    /// 기한이 가깝거나 지난 약속. 추적을 끄면 찾아 둔 약속도 숨긴다.
    var pressingPromises: [Promise] {
        alerts.tracksPromises ? library.pressingPromises(at: clock, calendar: calendar) : []
    }

    func setTracksPromises(_ isOn: Bool) async {
        alerts.tracksPromises = isOn
        // 알림을 거부해도 승인함과 숫자로는 볼 수 있으므로 끄지 않는다.
        if isOn { _ = await mayNotify() }
    }

    func settlePromise(_ id: String, as status: Promise.Status) { commit(library.settlingPromise(id, as: status, now: .now)) }

    /// 한 통씩 처리하고 바로 저장한다. 도중에 멈추면 false를 돌려준다.
    func findPromises(while mayContinue: @MainActor () -> Bool) async throws -> Bool {
        guard alerts.tracksPromises else { return true }
        mailStatus = "보낸 메일을 읽는 중…"
        let batch = try await mailService.messages(from: .sent)
        try Task.checkCancellation()
        skippedSentCount = batch.totalCount - batch.messages.count
        let mails = batch.messages.filter(library.needsPromiseCheck)
        let finder = PromiseFinder(model: engine, calendar: calendar)
        for (index, mail) in mails.enumerated() {
            guard mayContinue(), alerts.tracksPromises else { return false }
            mailStatus = "보낸 메일에서 약속 찾는 중… \(index + 1)/\(mails.count)"
            let result = try await finder.find(in: mail)
            // 중단된 모델은 쓰다 만 답을 돌려줄 수 있다.
            try Task.checkCancellation()
            commit(library.recording(result, for: mail, now: .now))
        }
        return true
    }

    func remindPromises() async {
        guard alerts.tracksPromises else { return }
        let promises = library.promisesToRemind(at: .now, calendar: calendar)
        guard let reminder = Announcement(reminding: promises, at: .now, calendar: calendar) else { return }
        // 먼저 표시해 두어, 알림이 실패해도 1분마다 되풀이하지 않는다.
        commit(library.markingReminded(promises.map(\.id)))
        await notify(reminder)
    }
}
