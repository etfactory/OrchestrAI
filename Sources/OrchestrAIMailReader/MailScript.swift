import OrchestrAICore

/// 최근에 받거나 보낸 메일, 또는 받은 메일 한 통을 읽는다.
///
/// macOS의 Mail 권한은 Mail이 할 수 있는 모든 일을 허용하므로, 읽기만 한다는 약속은 이 스크립트가
/// 지킨다. 바뀌는 값은 메일 번호인 정수 하나뿐이며, 사용자나 모델, 메일의 글은 넣지 않는다.
enum MailScript {
    static let received = source(
        mailbox: "inbox", date: "dateReceived", filter: newer("dateReceived", days: 1), limit: 20, person: sender)
    static let sent = source(
        mailbox: "sentMailbox", date: "dateSent", filter: newer("dateSent", days: 3), limit: 100,
        person: "message.toRecipients().map((to) => to.name() || to.address()).join(', ')")
    private static let sender = "message.sender()"

    static func single(id: Int) -> String {
        source(mailbox: "inbox", date: "dateReceived", filter: "id: \(id)", limit: 1, person: sender)
    }

    private static func newer(_ date: String, days: Int) -> String {
        "\(date): { _greaterThan: new Date(Date.now() - \(days) * 24 * 60 * 60 * 1000) }"
    }

    private static func source(mailbox: String, date: String, filter: String, limit: Int, person: String) -> String { """
        const mail = Application("Mail");
        const recent = mail.\(mailbox).messages.whose({ \(filter) });
        const dates = recent.\(date)();
        const found = recent();
        const newest = found
            .map((message, index) => ({ message, date: dates[index] }))
            .sort((a, b) => b.date - a.date)
            .slice(0, \(limit));
        const read = (get) => { try { return String(get() ?? ""); } catch { return ""; } };
        JSON.stringify({
            total: found.length,
            mails: newest.map(({ message, date }) => ({
                id: String(message.id()),
                sender: read(() => \(person)),
                subject: read(() => message.subject()),
                date: date.toISOString(),
                body: read(() => message.content()).slice(0, \(Prompts.maxMailBodyLength)),
            })),
        });
        """ }
}
