import Foundation
import OrchestrAICore

/// 사용자가 누른 것만 미리 알림에 추가한다.
extension AppModel {
    func readReminders() async {
        let due = await reminderService.due(by: .now, calendar: calendar)
        // 1분마다 읽으므로, 바뀌지 않았으면 화면을 다시 그리지 않는다.
        if due != reminders { reminders = due }
    }

    func connectReminders() async {
        do {
            try await reminderService.requestAccess()
            await readReminders()
        } catch {
            notice = error.localizedDescription
        }
    }

    func addReminder(for promise: Promise) {
        guard !promise.isInReminders else { return }
        add(ReminderDraft(promise), id: promise.id) { $0.markingInReminders(promise.id) }
    }

    func addReminder(forTaskAt index: Int, in chatID: UUID, _ messageID: UUID) {
        guard let task = library.memo(in: chatID, messageID)?.tasks[index], !task.isAdded else { return }
        add(ReminderDraft(task), id: Self.taskID(index, messageID)) { $0.addingMemoTask(at: index, in: chatID, messageID) }
    }

    static func taskID(_ index: Int, _ messageID: UUID) -> String { "\(messageID)-\(index)" }

    /// 두 번 눌러도 하나만 추가한다.
    private func add(_ draft: ReminderDraft, id: String, mark: @escaping (ChatLibrary) -> ChatLibrary) {
        guard !addingReminders.contains(id) else { return }
        addingReminders = addingReminders.union([id])
        Task {
            do {
                try await reminderService.add(draft, calendar: calendar)
                commit(mark(library))
                await readReminders()
            } catch {
                notice = error.localizedDescription
            }
            addingReminders = addingReminders.subtracting([id])
        }
    }
}
