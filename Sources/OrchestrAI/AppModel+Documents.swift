import AppKit
import OrchestrAICore

/// 사용자가 고른 폴더의 문서를 읽어 두고, 질문에 맞는 부분을 찾는다.
extension AppModel {
    private static let checkInterval: TimeInterval = 30 * 60
    private static let indexFile = URL.applicationSupportDirectory.appending(path: "OrchestrAI/documents.index")

    func addDocumentFolder(_ folder: URL) {
        let id = UUID().uuidString
        do {
            try documentFolders.choose(folder, for: id)
        } catch CaptureFolderError.taken {
            notice = "이미 추가한 폴더입니다."
            return
        } catch {
            notice = error.localizedDescription
            return
        }
        unreadFolders.insert(id)
        workOnDocuments()
    }

    /// 폴더와 파일은 그대로 두고, 읽어 둔 글만 지운다.
    func removeDocumentFolder(_ id: String) {
        documentFolders.forget(id)
        documentProblems[id] = nil
        unreadFolders.remove(id)
        if folderReading?.id == id { folderReading?.task.cancel() }
        setDocuments(documents.replacing(folder: id, with: []))
        workOnDocuments()
    }

    func refreshDueDocuments() {
        guard !documentFolders.ids.isEmpty, Date.now.timeIntervalSince(lastDocumentCheck ?? .distantPast) > Self.checkInterval
        else { return }
        refreshDocuments()
    }

    func refreshDocuments() {
        lastDocumentCheck = .now
        unreadFolders.formUnion(documentFolders.ids)
        workOnDocuments()
    }

    /// 불러오기, 저장, 읽기를 한 줄로 세워 차례로 한다. 일하는 동안 생긴 일도 이어서 한다.
    func workOnDocuments() {
        guard documentTask == nil else { return }
        documentTask = Task {
            if !isDocumentsLoaded { await loadDocuments() }
            var canSave = true
            while true {
                // 뺀 폴더의 글이 파일에 오래 남지 않도록 저장이 먼저다.
                if hasUnsavedDocuments, canSave {
                    canSave = await saveDocuments()
                } else if let id = unreadFolders.popFirst() {
                    await readFolder(id)
                } else {
                    break
                }
            }
            documentStatus = nil
            documentTask = nil
        }
    }

    private func setDocuments(_ updated: DocumentIndex) {
        guard updated != documents || !isDocumentsLoaded else { return }
        documents = updated
        hasUnsavedDocuments = true
    }

    private func loadDocuments() async {
        defer { isDocumentsLoaded = true }
        let file = Self.indexFile
        // 마지막 폴더를 뺀 직후에 앱이 꺼졌어도 글이 남지 않게 한다.
        guard !documentFolders.ids.isEmpty else { return hasUnsavedDocuments = FileManager.default.fileExists(atPath: file.path) }
        guard let key = try? LibraryKey.load(mayCreate: false) else { return }
        let saved = await Task.detached { DocumentIndex.load(from: file, key: key) }.value?.documents ?? []
        let kept = saved.filter { document in documentFolders.ids.contains { $0 == document.source.folder } }
        documents = DocumentIndex(documents: kept)
        hasUnsavedDocuments = kept.count != saved.count
    }

    private func readFolder(_ id: String) async {
        let known = documents
        documentStatus = "문서를 확인하는 중…"
        let task = Task {
            try await documentFolders.use(id) { root in
                try await DocumentScanner.scan(root, folder: id, known: known) { index, count in
                    await MainActor.run { self.documentStatus = "문서 읽는 중… \(index)/\(count)" }
                } onPartial: { found in
                    await self.keepPartial(found, of: id)
                }
            }
        }
        folderReading = (id, task)
        let result = await task.result
        folderReading = nil
        // 읽는 동안 뺀 폴더의 글은 남기지 않는다.
        guard documentFolders.ids.contains(id) else { return }
        do {
            setDocuments(documents.replacing(folder: id, with: try result.get()))
            documentProblems[id] = nil
        } catch {
            documentProblems[id] = "폴더를 열 수 없어 예전에 읽은 내용을 그대로 씁니다."
        }
    }

    /// 다 읽기 전에 앱을 꺼도 처음부터 다시 읽지 않게 한다.
    private func keepPartial(_ found: [IndexedDocument], of id: String) async {
        guard documentFolders.ids.contains(id) else { return }
        setDocuments(documents.replacing(folder: id, with: found))
        // 실패하면 다 읽은 뒤에 다시 저장하고, 그때 알린다.
        try? await writeDocuments()
    }

    private func saveDocuments() async -> Bool {
        do {
            try await writeDocuments()
            return true
        } catch {
            notice = "문서에서 읽은 글을 저장하거나 지우지 못했습니다. 문서 화면에서 ‘지금 확인’을 눌러 다시 시도해 주세요.\n\(error.localizedDescription)"
            return false
        }
    }

    private func writeDocuments() async throws {
        let (index, file) = (documents, Self.indexFile)
        // 저장하는 동안 바뀐 내용은 다음 차례에 다시 저장한다.
        hasUnsavedDocuments = false
        do {
            if index.documents.isEmpty {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            } else {
                let key = try LibraryKey.load(mayCreate: false)
                try await Task.detached { try index.save(to: file, key: key) }.value
            }
        } catch {
            hasUnsavedDocuments = true
            throw error
        }
    }

    func answerFromDocuments(_ question: String, words: [String], chatID: UUID) async throws -> ChatMessage.Content {
        guard !documentFolders.ids.isEmpty else {
            return .text("아직 읽을 문서 폴더가 없습니다. 왼쪽의 문서에서 폴더를 추가하면 그 안에서 찾아 드리겠습니다.")
        }
        let index = documents
        let found = await Task.detached { index.search(words, limit: DocumentAnswerer.maxExcerpts) }.value
        guard !found.isEmpty else {
            return .text(isDocumentsLoaded && documentStatus == nil
                ? "추가한 폴더의 문서에서 관련된 내용을 찾지 못했습니다."
                : "아직 문서를 읽는 중이라 찾지 못했습니다. 다 읽은 뒤에 다시 물어봐 주세요.")
        }
        return try await DocumentAnswerer(model: engine).answer(question, from: found) { content in
            await self.show(content, status: "문서를 보고 답하는 중…", chatID: chatID)
        }
    }

    /// 파일을 실행하지 않고 Finder에서 위치만 보여 준다.
    func reveal(_ source: DocumentSource) {
        guard let folder = source.folder else { return }
        Task {
            do {
                try await documentFolders.use(folder) { root in
                    let file = root.appending(path: source.path)
                    guard FileManager.default.fileExists(atPath: file.path) else { throw CocoaError(.fileNoSuchFile) }
                    await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            } catch {
                notice = "파일을 찾을 수 없습니다. 옮기거나 지웠을 수 있습니다.\n\(source.path)"
            }
        }
    }
}
