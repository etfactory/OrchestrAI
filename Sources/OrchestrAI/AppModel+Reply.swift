import OrchestrAICore

/// 메일 한 통의 답장 초안. 메일 내용이 담길 수 있으므로 파일에는 저장하지 않는다.
struct ReplyDraft {
    var isOpen = true
    var direction = ""
    var text = ""
    var isWriting = false
    var problem: String?
    /// 다시 쓰기 전의 글. 사용자가 고친 내용을 잃지 않게 한다.
    var previous = ""

    mutating func start() {
        isWriting = true
        problem = nil
        previous = text
    }

    /// 끝까지 쓰지 못했으면 이전 글로 돌아간다. 이전 글이 없으면 쓰다 만 글이라도 남긴다.
    mutating func stop() {
        guard isWriting else { return }
        isWriting = false
        if !previous.isEmpty { text = previous }
    }

    /// 새 글과 이전 글을 맞바꾼다. 한 번 더 누르면 새 글로 돌아온다.
    mutating func swapWithPrevious() { (text, previous) = (previous, text) }
}

extension AppModel {
    func toggleReply(to mailID: String) {
        updateReply(to: mailID) { $0.isOpen.toggle() } orStart: { ReplyDraft() }
    }

    func writeReply(to item: MailDigestItem) {
        guard activity == nil, let direction = replies[item.id]?.direction else { return }
        updateReply(to: item.id) { $0.start() }
        run(Activity(chatID: nil, status: "답장을 쓰는 중…")) { [self] in
            do {
                let mail = try await mailService.message(for: item)
                try Task.checkCancellation()
                let writer = ReplyWriter(model: engine, calendar: calendar)
                let text = try await writer.write(to: mail, direction: direction) { text in
                    await self.showReply(text, to: item.id)
                }
                showReply(text, to: item.id)
                guard !Task.isCancelled else { return }
                updateReply(to: item.id) { $0.isWriting = false }
            } catch {
                guard !Task.isCancelled else { return }
                updateReply(to: item.id) {
                    $0.stop()
                    $0.problem = error.localizedDescription
                }
            }
        }
    }

    private func showReply(_ text: String, to mailID: String) {
        guard !Task.isCancelled else { return }
        updateReply(to: mailID) { $0.text = text }
    }

    func updateReply(
        to mailID: String, _ change: (inout ReplyDraft) -> Void, orStart start: () -> ReplyDraft? = { nil }
    ) {
        guard var reply = replies[mailID] else {
            replies[mailID] = start()
            return
        }
        change(&reply)
        replies[mailID] = reply
    }
}
