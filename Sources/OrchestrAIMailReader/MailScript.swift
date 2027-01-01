import OrchestrAICore

/// 최근 하루 동안 받은 편지함에 온 메일을 읽는다.
///
/// macOS의 Mail 권한은 Mail이 할 수 있는 모든 일을 허용하므로, 읽기만 한다는 약속은 이 스크립트가
/// 지킨다. 내용을 고정해 두고, 사용자나 모델, 메일의 글로 만들지 않는다.
enum MailScript {
    private static let maxMessages = 20

    static let source = """
        const mail = Application("Mail");
        const cutoff = new Date(Date.now() - 24 * 60 * 60 * 1000);
        const recent = mail.inbox.messages.whose({ dateReceived: { _greaterThan: cutoff } });
        const dates = recent.dateReceived();
        const found = recent();
        const newest = found
            .map((message, index) => ({ message, date: dates[index] }))
            .sort((a, b) => b.date - a.date)
            .slice(0, \(maxMessages));
        const read = (get) => { try { return String(get() ?? ""); } catch { return ""; } };
        JSON.stringify({
            total: found.length,
            mails: newest.map(({ message, date }) => ({
                id: String(message.id()),
                sender: read(() => message.sender()),
                subject: read(() => message.subject()),
                date: date.toISOString(),
                body: read(() => message.content()).slice(0, \(Prompts.maxMailBodyLength)),
            })),
        });
        """
}
