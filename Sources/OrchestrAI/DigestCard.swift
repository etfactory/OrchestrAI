import OrchestrAICore
import SwiftUI

struct DigestCard: View {
    let model: AppModel
    let chatID: UUID
    let messageID: UUID
    let items: [MailDigestItem]
    let totalCount: Int
    let isLive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("최근 24시간 메일 \(totalCount)통").font(.headline)
                if !isLive, totalCount > items.count {
                    Text("이 중 \(items.count)통만 정리했습니다.").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    DigestRow(item: item)
                    if let event = item.event {
                        MailEventRow(
                            model: model, location: EventLocation(chatID: chatID, messageID: messageID, mailID: item.id),
                            event: event, isLive: isLive)
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
    }
}

private struct DigestRow: View {
    let item: MailDigestItem

    private var badge: (text: String, color: Color) {
        switch item.status {
        case .high: ("중요", Theme.accent)
        case .normal: ("일반", .secondary)
        case .low: ("낮음", .secondary)
        case .failed: ("확인 필요", .red)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(badge.text).font(.caption.bold()).foregroundStyle(badge.color)
                Text(item.subject).font(.subheadline.bold()).lineLimit(1)
            }
            Text(item.summary).fixedSize(horizontal: false, vertical: true)
            if let action = item.action {
                Label(action, systemImage: "arrow.turn.down.right").foregroundStyle(.secondary)
            }
            Text(item.sender).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .textSelection(.enabled)
    }
}

/// An event found in a mail. It stays one line until the user opens it, so a digest remains easy to scan.
private struct MailEventRow: View {
    let model: AppModel
    let location: EventLocation
    let event: EventProposal
    /// Rows still move while mail is being summarized, so nothing can be opened or saved by a misplaced click.
    let isLive: Bool
    @State private var isOpen = false

    private var time: String {
        event.draft.start.formatted(
            .dateTime.month().day().weekday().hour(event.draft.isAllDay ? .omitted : .defaultDigits(amPM: .abbreviated))
                .minute(event.draft.isAllDay ? .omitted : .twoDigits))
    }

    private var label: (text: String, icon: String) {
        switch event.status {
        case .pending: ("일정 후보", "calendar.badge.plus")
        case .saved: ("캘린더에 추가함", "checkmark.circle.fill")
        case .dismissed: ("추가하지 않음", "xmark.circle")
        }
    }

    var body: some View {
        if event.status == .pending, !isLive {
            Button { isOpen.toggle() } label: { summary }
                .buttonStyle(HitAreaButtonStyle())
                .foregroundStyle(Theme.accent)
                .help(isOpen ? "일정 접기" : "일정 확인하기")
            if isOpen { EventView(model: model, location: location, event: event) }
        } else {
            summary.foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        Label("\(label.text): \(event.draft.title) · \(time)", systemImage: label.icon)
            .multilineTextAlignment(.leading)
    }
}
