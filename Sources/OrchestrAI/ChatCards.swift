import OrchestrAICore
import SwiftUI

struct EventCard: View {
    @Binding var draft: EventDraft
    let isSaving: Bool
    let onSave: () -> Void
    let onDismiss: () -> Void

    private var components: DatePicker.Components { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("이 일정을 추가할까요?").font(.headline)
            TextField("제목", text: Binding(get: { draft.title }, set: { draft = draft.with(title: $0) }))
            Toggle("하루 종일", isOn: Binding(
                get: { draft.isAllDay },
                set: { draft = draft.with(isAllDay: $0, calendar: Calendar(identifier: .gregorian)) }))
            DatePicker(
                "시작", selection: Binding(get: { draft.start }, set: { draft = draft.with(start: $0) }),
                displayedComponents: components)
            DatePicker(
                "종료", selection: Binding(get: { draft.end }, set: { draft = draft.with(end: $0) }),
                displayedComponents: components)
            TextField("장소 (선택)", text: Binding(
                get: { draft.location ?? "" }, set: { draft = draft.with(location: $0) }))
            if !draft.isValid {
                Text("제목을 적고, 종료를 시작보다 늦게 정해 주세요.").font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("취소", action: onDismiss)
                Button("캘린더에 추가", action: onSave).buttonStyle(.borderedProminent).disabled(!draft.isValid)
            }
        }
        .disabled(isSaving)
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .frame(maxWidth: 380)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
    }
}

/// An event that was already saved or dismissed.
struct EventSummary: View {
    let draft: EventDraft
    let status: EventStatus

    private var time: String {
        draft.start.formatted(date: .long, time: draft.isAllDay ? .omitted : .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(
                status == .saved ? "캘린더에 추가했습니다" : "추가하지 않았습니다",
                systemImage: status == .saved ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(status == .saved ? Theme.accent : .secondary)
            Text(draft.title).font(.headline)
            Text(time).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
    }
}

struct DigestCard: View {
    let items: [MailDigestItem]
    let totalCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("최근 24시간 메일 \(totalCount)통").font(.headline)
                if totalCount > items.count {
                    Text("이 중 \(items.count)통만 정리했습니다.").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(items) { DigestRow(item: $0) }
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
