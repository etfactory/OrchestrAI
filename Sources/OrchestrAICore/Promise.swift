import Foundation

/// 사용자가 보낸 메일에서 하겠다고 한 일.
public struct Promise: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case open, kept, dismissed }

    /// 시각 없이 날짜만 약속했을 때, 알림 시각을 정하는 기준.
    private static let endOfWork = 18
    private static let dayBefore: TimeInterval = 24 * 60 * 60
    private static let shortlyBefore: TimeInterval = 2 * 60 * 60

    public let id: String
    public let title: String
    /// 기한을 말하지 않았으면 nil.
    public let due: Date?
    let isAllDay: Bool
    public let recipient: String
    public let subject: String
    public let sentAt: Date
    public let status: Status
    let isReminded: Bool
    let settledAt: Date?
    /// 미리 알림에 추가했는지. 이 기능이 생기기 전에 저장한 약속에는 없다.
    private let wasAddedToReminders: Bool?
    public var isInReminders: Bool { wasAddedToReminders ?? false }

    init(
        id: String, title: String, due: Date?, isAllDay: Bool, recipient: String, subject: String, sentAt: Date,
        status: Status = .open, isReminded: Bool = false, settledAt: Date? = nil, isInReminders: Bool = false
    ) {
        self.id = id
        self.title = title
        self.due = due
        self.isAllDay = isAllDay
        self.recipient = recipient
        self.subject = subject
        self.sentAt = sentAt
        self.status = status
        self.isReminded = isReminded
        self.settledAt = settledAt
        wasAddedToReminders = isInReminders
    }

    public func isOverdue(at now: Date, calendar: Calendar) -> Bool {
        due?.isOver(isAllDay: isAllDay, at: now, calendar: calendar) ?? false
    }

    /// 기한을 짧게 적은 글. 기한이 없으면 nil.
    public func dueText(at now: Date, calendar: Calendar) -> String? {
        due?.dueText(isAllDay: isAllDay, at: now, calendar: calendar)
    }

    /// 이 시각부터 사용자가 신경 써야 한다. 하루 전이 이미 지난 급한 약속은 기한 직전에 알린다.
    func reminderDate(calendar: Calendar) -> Date? {
        guard let due else { return nil }
        let deadline = isAllDay ? calendar.date(bySettingHour: Self.endOfWork, minute: 0, second: 0, of: due) ?? due : due
        let early = deadline - Self.dayBefore
        return early > sentAt ? early : deadline - Self.shortlyBefore
    }

    func with(
        status: Status? = nil, isReminded: Bool? = nil, settledAt: Date? = nil, isInReminders: Bool? = nil
    ) -> Promise {
        Promise(
            id: id, title: title, due: due, isAllDay: isAllDay, recipient: recipient, subject: subject, sentAt: sentAt,
            status: status ?? self.status, isReminded: isReminded ?? self.isReminded,
            settledAt: settledAt ?? self.settledAt, isInReminders: isInReminders ?? self.isInReminders)
    }
}

/// 약속을 찾아본 보낸 메일. 같은 메일을 두 번 읽지 않게 한다.
public struct SentRecord: Codable, Equatable, MailIdentity, Sendable {
    let id: String
    let receivedAt: Date
    let attempts: Int
    let isFailed: Bool
}

extension ChatLibrary {
    public var openPromises: [Promise] {
        promises.filter { $0.status == .open }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }

    /// 끝내 읽지 못한 보낸 메일의 수. 사용자가 직접 확인할 수 있게 알린다.
    public var unreadSentCount: Int { sentLog.count { $0.isFailed && $0.attempts >= ModelRetry.maxAttempts } }

    /// 기한이 가깝거나 지난 약속.
    public func pressingPromises(at now: Date, calendar: Calendar) -> [Promise] {
        openPromises.filter { $0.reminderDate(calendar: calendar).map { $0 <= now } ?? false }
    }

    public func promisesToRemind(at now: Date, calendar: Calendar) -> [Promise] {
        pressingPromises(at: now, calendar: calendar).filter {
            !$0.isReminded && !$0.isOverdue(at: now, calendar: calendar)
        }
    }

    public func markingReminded(_ ids: [String]) -> ChatLibrary {
        with(promises: promises.map { ids.contains($0.id) ? $0.with(isReminded: true) : $0 })
    }

    public func markingInReminders(_ id: String) -> ChatLibrary {
        with(promises: promises.map { $0.id == id ? $0.with(isInReminders: true) : $0 })
    }

    public func settlingPromise(_ id: String, as status: Promise.Status, now: Date) -> ChatLibrary {
        with(promises: promises.map { $0.id == id ? $0.with(status: status, settledAt: now) : $0 })
    }

    public func needsPromiseCheck(_ mail: MailMessage) -> Bool {
        guard let known = sentLog.first(where: { $0.isSameMail(as: mail) }) else { return true }
        return known.isFailed && known.attempts < ModelRetry.maxAttempts
    }

    public func recording(_ result: PromiseFinder.Result, for mail: MailMessage, now: Date) -> ChatLibrary {
        let found = if case .found(let found) = result { found } else { [Promise]() }
        let attempts = (sentLog.first { $0.isSameMail(as: mail) }?.attempts ?? 0) + 1
        let record = SentRecord(id: mail.id, receivedAt: mail.receivedAt, attempts: attempts, isFailed: result == .failed)
        let oldest = now - Self.memory
        return with(
            promises: (promises + found).filter { $0.status == .open || ($0.settledAt ?? $0.sentAt) > oldest },
            sentLog: (sentLog.filter { $0.id != mail.id } + [record]).filter { $0.receivedAt > oldest })
    }
}
