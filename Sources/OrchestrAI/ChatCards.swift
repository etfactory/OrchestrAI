import OrchestrAICore
import SwiftUI

/// A proposed event: a form while it waits for the user, then a short result.
struct EventView: View {
    let model: AppModel
    let location: EventLocation
    let event: EventProposal
    /// Leaves the form's space in place after a decision, so that nothing below moves under the pointer.
    var keepsHeight = false

    var body: some View {
        if event.status == .pending {
            EventCard(
                draft: Binding(get: { event.draft }, set: { model.edit($0, at: location) }),
                isSaving: model.isSaving(location),
                onSave: { model.saveEvent(at: location) },
                onDismiss: { model.dismissEvent(at: location) })
        } else {
            ZStack(alignment: .topLeading) {
                if keepsHeight {
                    EventCard(draft: .constant(event.draft), isSaving: false, onSave: {}, onDismiss: {}).hidden()
                }
                EventSummary(draft: event.draft, status: event.status)
            }
        }
    }
}

private struct EventCard: View {
    @Binding var draft: EventDraft
    let isSaving: Bool
    let onSave: () -> Void
    let onDismiss: () -> Void

    private var components: DatePicker.Components { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("이 일정을 추가할까요?").font(.headline)
            TextField("제목", text: Binding(get: { draft.title }, set: { draft = draft.with(title: $0) }), axis: .vertical)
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
                get: { draft.location ?? "" }, set: { draft = draft.with(location: $0) }), axis: .vertical)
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
private struct EventSummary: View {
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
