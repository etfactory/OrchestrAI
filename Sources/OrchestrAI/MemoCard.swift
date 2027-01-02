import AppKit
import OrchestrAICore
import SwiftUI

/// 정리한 음성 메모. 할 일은 누른 것만 미리 알림에 추가한다.
struct MemoCard: View {
    let model: AppModel
    let chatID: UUID
    let messageID: UUID
    let memo: VoiceMemo
    /// 아직 정리하는 중인지.
    let isLive: Bool
    @State private var showsTranscript = false
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(memo.name, systemImage: "waveform").font(.headline).lineLimit(1)
            if isLive {
                Text("받아쓴 글을 정리하고 있습니다…").foregroundStyle(.secondary)
            } else if memo.points.isEmpty, memo.tasks.isEmpty {
                Text("정리할 내용을 찾지 못했습니다. 아래에서 받아쓴 글을 확인해 주세요.").foregroundStyle(.secondary)
            } else if memo.isPartial {
                Text("녹음의 일부는 정리하지 못했습니다. 전체 내용은 받아쓴 글에 있습니다.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = memo.problem { Text(problem).font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(memo.points.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .firstTextBaseline) {
                    Text("•").accessibilityHidden(true)
                    Text(point).textSelection(.enabled)
                }
            }
            if !memo.tasks.isEmpty {
                Text("할 일").font(.headline).padding(.top, 4)
                ForEach(Array(memo.tasks.enumerated()), id: \.offset) { index, task in row(task, at: index) }
            }
            DisclosureGroup("받아쓴 글", isExpanded: $showsTranscript) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(memo.transcript).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button(isCopied ? "복사했습니다" : "복사") {
                        NSPasteboard.general.copy(memo.transcript)
                        isCopied = true
                    }
                }
                .padding(.top, 6)
            }
            Text("이름이나 숫자는 잘못 들었을 수 있으니 확인해 주세요.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ task: MemoTask, at index: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                if let due = ReminderDraft(task).dueText(at: model.clock, calendar: model.calendar) {
                    Text(due).font(.caption).foregroundStyle(Theme.accent)
                }
            }
            Spacer()
            ReminderButton(isAdded: task.isAdded, isAdding: model.addingReminders.contains(AppModel.taskID(index, messageID))) {
                model.addReminder(forTaskAt: index, in: chatID, messageID)
            }
        }
    }
}

/// 미리 알림에 추가하는 버튼. 추가한 뒤에도 자리를 지켜, 옆의 버튼이 움직이지 않게 한다.
struct ReminderButton: View {
    let isAdded: Bool
    let isAdding: Bool
    let action: () -> Void

    var body: some View {
        Button("미리 알림에 추가", action: action)
            .disabled(isAdding || isAdded)
            .opacity(isAdded ? 0 : 1)
            .allowsHitTesting(!isAdded)
            .accessibilityHidden(isAdded)
            .overlay(alignment: .leading) {
                if isAdded { Label("추가했습니다", systemImage: "checkmark").foregroundStyle(.secondary) }
            }
    }
}
