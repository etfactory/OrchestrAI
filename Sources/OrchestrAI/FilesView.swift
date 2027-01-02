import OrchestrAICore
import SwiftUI

/// 정리할 폴더를 고르고, 제안을 보고 옮기는 화면.
struct FilesView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel
    /// 결정한 카드는 화면을 다시 열 때까지 제자리에 둔다. 다음 카드가 포인터 밑으로 올라오지 않게 하기 위해서다.
    @State private var shownIDs: [UUID] = []
    @State private var movedIDs: [UUID] = []

    private var waitingIDs: [UUID] { model.library.waitingFiles.map(\.id) }
    private var shown: [FileProposal] { files(shownIDs) }
    private var moved: [FileProposal] { files(movedIDs) }

    private func files(_ ids: [UUID]) -> [FileProposal] {
        ids.compactMap { id in model.library.files.first { $0.id == id } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if model.hasTidyFolder, shown.isEmpty { Text("정리할 파일이 없습니다.").foregroundStyle(.secondary) }
                ForEach(shown) { FileCard(model: model, file: $0) }
                if !moved.isEmpty {
                    Text("최근에 옮긴 파일").font(.headline).foregroundStyle(.secondary)
                    ForEach(moved) { FileCard(model: model, file: $0) }
                }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .onAppear {
            shownIDs = waitingIDs
            movedIDs = model.library.files.filter { if case .moved = $0.status { true } else { false } }.map(\.id).reversed()
        }
        .onChange(of: waitingIDs) { shownIDs += waitingIDs.filter { !shownIDs.contains($0) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("파일 정리").font(.title2.weight(.semibold))
                Spacer()
                if model.fileTask != nil {
                    Button("중지") { model.fileTask?.cancel() }
                } else if model.hasTidyFolder {
                    Button("지금 살펴보기", action: model.checkFilesNow).disabled(model.activity != nil || model.mailTask != nil)
                }
            }
            Text("폴더에 새로 생긴 파일을 읽고 알아보기 쉬운 이름과 넣을 곳을 제안합니다. ‘옮기기’를 누를 때만 그 폴더 안의 하위 폴더로 옮기고, 지우거나 덮어쓰지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("정리할 폴더")
                Spacer()
                Text(model.tidyPath ?? (model.hasTidyFolder ? "찾을 수 없는 폴더" : "고르지 않음"))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if model.hasTidyFolder { Button("빼기", action: model.forgetTidyFolder) }
                Button("고르기…", action: choose)
            }
            if model.hasTidyFolder {
                SettingRow(title: "새 파일 자동으로 살펴보기", isOn: Binding(
                    get: { model.alerts.tidiesFiles }, set: { model.alerts.tidiesFiles = $0 }))
                    .help("전원이 연결되어 있고 Mac을 2분 넘게 쓰지 않을 때 10분마다 살펴봅니다")
            }
            if let problem = model.fileProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            // 상태가 바뀌어도 카드가 밀리지 않도록 자리를 늘 차지한다.
            Text(model.fileStatus ?? (model.uncheckedFileCount > 0 ? "아직 살펴보지 않은 파일 \(model.uncheckedFileCount)개" : " "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
    }

    private func choose() {
        guard let folder = chooseFile(.folder, message: "정리할 폴더를 골라 주세요. 예: 다운로드") else { return }
        model.chooseTidyFolder(folder)
    }
}

private struct FileCard: View {
    let model: AppModel
    let file: FileProposal
    @State private var name: String
    @State private var folder: String

    init(model: AppModel, file: FileProposal) {
        self.model = model
        self.file = file
        _name = State(initialValue: file.newName)
        _folder = State(initialValue: file.folder)
    }

    private var folders: [String] {
        let all = [file.folder] + model.tidySubfolders + FileNamer.folders
        return all.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(file.name).font(.headline).lineLimit(1).truncationMode(.middle).help(file.name)
            Text(file.summary.nonBlank ?? "내용을 읽지 못해 이름과 종류만 보고 제안했습니다.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("새 이름", text: $name)
                if !file.fileExtension.isEmpty { Text("." + file.fileExtension).foregroundStyle(.secondary) }
                Picker("넣을 폴더", selection: $folder) { ForEach(folders, id: \.self) { Text($0) } }
                    .labelsHidden().fixedSize()
            }
            .disabled(file.status != .pending)
            HStack {
                switch file.status {
                case .pending:
                    Button("옮기기") { model.moveFile(file, as: name, into: folder) }.disabled(name.nonBlank == nil)
                    Button("그대로 두기") { model.keepFile(file) }
                case .moved(let path, _):
                    Label(path, systemImage: "checkmark.circle.fill").lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary).help(path)
                    Button("되돌리기") { model.moveFileBack(file) }
                case .dismissed:
                    Label("그대로 두었습니다", systemImage: "minus.circle").foregroundStyle(.secondary)
                }
            }
            .disabled(model.movingFiles.contains(file.id))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
