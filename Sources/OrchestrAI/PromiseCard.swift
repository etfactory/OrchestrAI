import OrchestrAICore
import SwiftUI

/// 사용자가 한 약속 하나와, 그에 대한 결정.
struct PromiseCard: View {
    let model: AppModel
    let promise: Promise

    private var details: String {
        [promise.recipient, promise.subject].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(promise.title).font(.headline)
                Spacer()
                if let due = promise.dueText(at: model.clock, calendar: model.calendar) {
                    Text(due).foregroundStyle(
                        promise.isOverdue(at: model.clock, calendar: model.calendar) ? .red : Theme.accent)
                }
            }
            Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            switch promise.status {
            case .open:
                HStack {
                    Button("지켰어요") { model.settlePromise(promise.id, as: .kept) }
                    Button("약속이 아니에요") { model.settlePromise(promise.id, as: .dismissed) }
                    Spacer()
                    ReminderButton(isAdded: promise.isInReminders, isAdding: model.addingReminders.contains(promise.id)) {
                        model.addReminder(for: promise)
                    }
                }
            case .kept: Label("지켰습니다", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            case .dismissed: Label("약속에서 뺐습니다", systemImage: "minus.circle").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
