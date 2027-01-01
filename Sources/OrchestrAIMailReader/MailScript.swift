import OrchestrAICore

/// Reads the newest inbox mail of the last day.
///
/// macOS permission for Mail covers everything Mail can do, so reading only is a promise kept by this
/// script. Keep it constant: never build it from user, model, or mail text.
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
