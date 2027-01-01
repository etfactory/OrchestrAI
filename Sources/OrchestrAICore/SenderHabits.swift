import Foundation

/// 사용자의 결정으로 짐작한 발신자의 중요도.
public enum SenderStanding: Equatable, Sendable {
    case preferred, ignored
}

/// 메일 한 통에 대한 결정. 메일마다 하나만 남겨, 같은 메일을 여러 번 세지 않는다.
struct SenderDecision: Codable, Equatable, MailIdentity, Sendable {
    let id: String
    let receivedAt: Date
    let address: String
    /// 일정을 추가하거나 답장을 복사했으면 true, 중요하지 않다고 했으면 false.
    let isHandled: Bool
    let date: Date
}

extension ChatLibrary {
    /// 한 번의 결정은 우연일 수 있다.
    private static let minDecisions = 2
    private static let habitMemory: TimeInterval = 180 * 24 * 60 * 60

    public func learning(from mail: MailDigestItem, isHandled: Bool, now: Date) -> ChatLibrary {
        let decision = SenderDecision(
            id: mail.id, receivedAt: mail.receivedAt, address: Self.address(of: mail.sender), isHandled: isHandled, date: now)
        let kept = senderDecisions.filter { !$0.isSameMail(as: mail) && Self.isRemembered($0, at: now) }
        return with(senderDecisions: kept + [decision])
    }

    private static func isRemembered(_ decision: SenderDecision, at now: Date) -> Bool {
        decision.date > now - habitMemory
    }

    /// 중요하지 않은 메일로 처리한다. 아직 추가할 수 있는 일정이 있으면 함께 취소한다.
    public func ignoringMail(_ mail: MailDigestItem, now: Date, calendar: Calendar) -> ChatLibrary {
        let event = inbox.first { $0.mail.isSameMail(as: mail) }?.openEvent(at: now, calendar: calendar)
        let dismissed = event.map {
            replacingEvent(at: EventLocation(inboxMailID: mail.id), with: EventProposal(draft: $0.draft, status: .dismissed))
        }
        return (dismissed ?? self).learning(from: mail, isHandled: false, now: now).finishingMail(mail.id)
    }

    public func standing(of sender: String, at now: Date) -> SenderStanding? {
        let address = Self.address(of: sender)
        // 읽지 못한 발신자들을 한 사람으로 여기지 않는다.
        guard !address.isEmpty else { return nil }
        let decisions = senderDecisions.filter { $0.address == address && Self.isRemembered($0, at: now) }
        let handled = decisions.count { $0.isHandled }
        let ignored = decisions.count - handled
        if handled >= Self.minDecisions, handled > ignored { return .preferred }
        if ignored >= Self.minDecisions, ignored > handled { return .ignored }
        return nil
    }

    public func forgettingSender(_ sender: String) -> ChatLibrary {
        let address = Self.address(of: sender)
        return with(senderDecisions: senderDecisions.filter { $0.address != address })
    }

    /// 중요하지 않다고 표시한 메일인지 여부.
    public func isIgnored(_ mail: MailDigestItem) -> Bool {
        senderDecisions.contains { $0.isSameMail(as: mail) && !$0.isHandled }
    }

    /// 결정을 기다리는 메일. 자주 처리한 발신자가 위로, 중요하지 않다고 한 발신자가 아래로 온다.
    /// 잘못 배웠을 수 있으므로 순서만 바꾸고 빼지는 않는다.
    public func waitingMail(at now: Date, calendar: Calendar) -> [InboxItem] {
        let waiting = inbox.filter { $0.needsDecision(at: now, calendar: calendar) }
            .map { (item: $0, standing: standing(of: $0.mail.sender, at: now)) }
        return [.preferred, nil, .ignored].flatMap { standing in
            waiting.filter { $0.standing == standing }.map(\.item)
        }
    }

    /// 이름은 누구나 바꿔 쓸 수 있으므로 주소만 본다.
    private static func address(of sender: String) -> String {
        let bracketed = sender.firstMatch(of: /<([^<>]+)>\s*$/).map { String($0.1) }
        return (bracketed ?? sender).trimmingCharacters(in: .whitespaces).lowercased()
    }
}
