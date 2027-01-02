import OrchestrAICore
import SwiftUI

/// 읽을 폴더를 고르고, 무엇을 읽었는지 보는 화면.
struct DocumentsView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("문서").font(.title2.weight(.semibold))
                    Spacer()
                    Button("지금 확인", action: model.refreshDocuments)
                        .disabled(model.documentStatus != nil || (model.documentFolders.ids.isEmpty && !model.hasUnsavedDocuments))
                    Button("폴더 추가…", action: add)
                }
                Text("폴더를 추가하면 그 안의 문서를 읽어 두고 채팅에서 답합니다. 예: “전세 보증금 얼마였지?”\n파일을 바꾸거나 지우지 않고, 읽은 글은 암호화해 이 Mac에만 둡니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("PDF, 워드, 메모장, 마크다운, CSV, 사진 속 글자를 읽습니다. 글자가 사진으로 된 PDF는 앞의 30쪽까지 읽습니다. 한글(HWP) 파일은 아직 읽지 못합니다.")
                    .font(.caption).foregroundStyle(.secondary)
                if let status = model.documentStatus { Text(status).foregroundStyle(Theme.accent) }
                if model.documentFolders.ids.isEmpty { Text("추가한 폴더가 없습니다.").foregroundStyle(.secondary) }
                ForEach(model.documentFolders.ids, id: \.self) { DocumentFolderCard(model: model, id: $0) }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private func add() {
        guard let folder = chooseFile(.folder, message: "문서를 읽을 폴더를 골라 주세요. 그 안의 폴더까지 읽습니다.") else { return }
        model.addDocumentFolder(folder)
    }
}

private struct DocumentFolderCard: View {
    private static let maxProblems = 20
    let model: AppModel
    let id: String
    @State private var showsProblems = false

    private var documents: [IndexedDocument] { model.documents.documents(in: id) }
    private var failed: [IndexedDocument] { documents.filter { $0.problem != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.documentFolders.paths[id] ?? "찾을 수 없는 폴더").font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("빼기") { model.removeDocumentFolder(id) }.help("파일은 그대로 두고, 읽어 둔 글만 지웁니다")
            }
            Text("읽은 문서 \(documents.count - failed.count)개").foregroundStyle(.secondary)
            if documents.count >= DocumentScanner.maxDocuments {
                Text("문서가 많아 \(DocumentScanner.maxDocuments)개까지만 읽었습니다.").font(.caption).foregroundStyle(.red)
            }
            if let problem = model.documentProblems[id] { Text(problem).font(.caption).foregroundStyle(.red) }
            if !failed.isEmpty {
                DisclosureGroup("읽지 못한 파일 \(failed.count)개", isExpanded: $showsProblems) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(failed.prefix(Self.maxProblems), id: \.source) { Text("\($0.source.path): \($0.problem ?? "")") }
                        if failed.count > Self.maxProblems { Text("그 밖에 \(failed.count - Self.maxProblems)개") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

/// 문서를 보고 쓴 답과, 그 답의 근거가 된 파일.
struct DocumentAnswerView: View {
    let model: AppModel
    let text: String
    let sources: [DocumentSource]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).textSelection(.enabled)
            VStack(alignment: .leading, spacing: 2) {
                Text("읽은 파일").font(.caption).foregroundStyle(.secondary)
                ForEach(sources, id: \.self) { source in
                    // 채팅에 놓은 파일은 위치를 기억하지 않아 이름만 보여 준다.
                    if source.folder == nil {
                        Label(source.name, systemImage: "doc.text").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button(source.name, systemImage: "doc.text") { model.reveal(source) }
                            .buttonStyle(.plain).font(.caption).foregroundStyle(Theme.accent)
                            .help("Finder에서 보기: \(source.path)")
                    }
                }
            }
        }
    }
}
