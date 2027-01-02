import OrchestrAICore
import SwiftUI

/// 백업의 암호를 묻고, 되살리기 전에 무엇이 바뀌는지 보여 준다.
struct BackupSheet: View {
    private enum Step {
        case password
        case confirm(ChatLibrary)
        case done(String)
    }

    let model: AppModel
    let prompt: BackupPrompt
    @State private var step = Step.password
    @State private var password = ""
    @State private var repeated = ""
    @State private var problem: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch (step, prompt) {
            case (.password, .export): exportForm
            case (.password, .restore(let data, _)): restoreForm(data)
            case (.confirm(let library), _): confirmation(library)
            case (.done(let message), _):
                Text(message).textSelection(.enabled)
                SheetButton(title: "닫기", isMain: true) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 380)
        .interactiveDismissDisabled(isWorking)
        .appStyle()
    }

    @ViewBuilder private var exportForm: some View {
        Text("백업 내보내기").font(.headline)
        Text("채팅, 승인함, 약속, 플러그인, 지켜보는 페이지, 작업 리포트를 암호로 잠근 파일 하나에 담습니다. 플러그인이 저장한 사진과 알림 설정은 들어가지 않습니다.")
            .foregroundStyle(.secondary)
        Text("암호를 잊으면 이 백업을 열 방법이 없습니다.").bold()
        SheetField(title: "암호 (8자 이상)", text: $password, isSecret: true, startsFocused: true, onSubmit: export)
        SheetField(title: "암호 한 번 더", text: $repeated, isSecret: true, onSubmit: export)
        buttons("내보내기…", action: export)
    }

    @ViewBuilder private func restoreForm(_ data: Data) -> some View {
        Text("백업 가져오기").font(.headline)
        Text("백업을 만들 때 정한 암호를 입력해 주세요.").foregroundStyle(.secondary)
        SheetField(title: "암호", text: $password, isSecret: true, startsFocused: true) { open(data) }
        buttons("열기") { open(data) }
    }

    @ViewBuilder private func confirmation(_ restored: ChatLibrary) -> some View {
        Text("지금 기록을 백업으로 바꿀까요?").font(.headline)
        Text("백업\(savedAt): \(summary(restored))")
        if model.storageProblem == nil {
            Text("지금: \(summary(model.library))")
            Text("지금 기록은 앱에서 사라집니다. 잠긴 사본은 남지만 앱에서 바로 되돌릴 수는 없으니, 필요하면 먼저 내보내세요.").bold()
        } else {
            Text("열지 못한 기존 파일은 사본을 남겨 둡니다.").foregroundStyle(.secondary)
        }
        let sites = restored.plugins.map { ($0.manifest.name, $0.manifest.host, $0.isOn) }
            + restored.watches.map { ($0.name, $0.manifest.host, $0.isOn) }
        if !sites.isEmpty {
            Text("다음 사이트에 인터넷으로 연결합니다.\n" + sites
                .map { name, host, isOn in "\(name) (\(host))\(isOn ? "" : " - 꺼짐")" }.joined(separator: "\n"))
                .foregroundStyle(.secondary)
        }
        buttons("바꾸기") {
            work {
                try model.restore(restored)
                step = .done("백업에서 되살렸습니다.")
            }
        }
    }

    private func buttons(_ title: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            SheetButton(title: "취소") { dismiss() }.keyboardShortcut(.cancelAction)
            SheetButton(title: title, isMain: true, action: action)
        }
        .disabled(isWorking)
    }

    /// 여러 백업 중 어느 것인지 알아볼 수 있게 한다.
    private var savedAt: String {
        guard case .restore(_, let date?) = prompt else { return "" }
        return " (\(date.formatted(date: .abbreviated, time: .shortened)))"
    }

    private func summary(_ library: ChatLibrary) -> String {
        "채팅 \(library.chats.count)개, 승인함 \(library.inbox.count)개, 약속 \(library.promises.count)개, 플러그인 \(library.plugins.count)개, 지켜보는 페이지 \(library.watches.count)개, 작업 리포트 \(library.reports.count)개"
    }

    private func export() {
        problem = LibraryBackup.problem(with: password, repeated: repeated)
        guard problem == nil else { return }
        work {
            guard let file = try await model.exportBackup(password: password) else { return }
            step = .done("백업을 저장했습니다.\n\(file.path)")
        }
    }

    private func open(_ data: Data) {
        work { step = .confirm(try await AppModel.openBackup(data, password: password)) }
    }

    private func work(_ action: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        problem = nil
        Task {
            do { try await action() } catch { problem = error.localizedDescription }
            isWorking = false
        }
    }
}
