import OrchestrAICore
import SwiftUI

/// 제안된 일정. 결정을 기다리는 동안은 입력 양식으로, 그 뒤에는 짧은 결과로 보인다.
struct EventView: View {
    let model: AppModel
    let location: EventLocation
    let event: EventProposal
    /// 결정한 뒤에도 양식의 자리를 남겨, 아래 내용이 포인터 밑으로 움직이지 않게 한다.
    var keepsHeight = false

    var body: some View {
        if event.status == .pending {
            EventCard(
                draft: Binding(get: { event.draft }, set: { model.edit($0, at: location) }),
                calendar: model.calendar,
                isSaving: model.isSaving(location),
                onSave: { model.saveEvent(at: location) },
                onDismiss: { model.dismissEvent(at: location) })
        } else {
            ZStack(alignment: .topLeading) {
                if keepsHeight {
                    EventCard(
                        draft: .constant(event.draft), calendar: model.calendar, isSaving: false, onSave: {}, onDismiss: {}
                    ).hidden()
                }
                EventSummary(draft: event.draft, status: event.status)
            }
        }
    }
}

private struct EventCard: View {
    @Binding var draft: EventDraft
    let calendar: Calendar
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
                set: { draft = draft.with(isAllDay: $0, calendar: calendar) }))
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
        .frame(maxWidth: 352)
        .card()
    }
}

/// 이미 저장했거나 취소한 일정.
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
        .card()
    }
}
