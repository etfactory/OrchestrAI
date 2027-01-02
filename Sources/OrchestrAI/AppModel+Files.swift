import AppKit
import OrchestrAICore

/// 고른 폴더의 새 파일을 살펴보고 이름과 옮길 곳을 제안한다. 옮기는 것은 사용자가 누를 때뿐이다.
extension AppModel {
    private static let tidyID = "tidy"
    /// 제안이 너무 많이 쌓이지 않게 한다.
    private static let maxWaitingFiles = 20

    var tidyPath: String? { tidyFolder.paths[Self.tidyID] }
    var hasTidyFolder: Bool { !tidyFolder.ids.isEmpty }

    func chooseTidyFolder(_ folder: URL) {
        let isSame = tidyPath == folder.path
        do {
            try tidyFolder.choose(folder, for: Self.tidyID)
        } catch {
            notice = error.localizedDescription
            return
        }
        if !isSame { forgetFiles() }
        alerts.tidiesFiles = true
        // 지금 다른 일을 하고 있어도 끝나는 대로 살펴본다.
        lastFileCheck = nil
        checkFilesNow()
    }

    func forgetTidyFolder() {
        tidyFolder.forget(Self.tidyID)
        alerts.tidiesFiles = false
        forgetFiles()
    }

    /// 예전 폴더의 제안과 되돌리기 기록은 새 폴더에 맞지 않는다.
    private func forgetFiles() {
        fileTask?.cancel()
        fileProblem = nil
        tidySubfolders = []
        uncheckedFileCount = 0
        commit(library.clearingFiles())
    }

    func checkFilesNow() { checkFiles { true } }

    func checkDueFiles() {
        guard alerts.tidiesFiles, AutomationRule.isDue(lastCheck: lastFileCheck, now: .now), MacConditions.now.allowIdleWork
        else { return }
        checkFiles { self.alerts.tidiesFiles && MacConditions.now.allowIdleWork }
    }

    private func checkFiles(while mayContinue: @escaping @MainActor () -> Bool) {
        guard hasTidyFolder, activity == nil, backgroundTasks.allSatisfy({ $0 == fileTask }) else { return }
        // 폴더를 바꾸면서 멈춘 작업이 다 끝난 뒤에 시작한다.
        let previous = fileTask
        guard previous?.isCancelled ?? true else { return }
        fileProblem = nil
        fileStatus = "새 파일을 찾는 중…"
        fileTask = Task {
            await previous?.value
            do {
                try Task.checkCancellation()
                try await proposeFiles(while: mayContinue)
                lastFileCheck = .now
            } catch {
                if !Task.isCancelled {
                    lastFileCheck = .now
                    fileProblem = error is CaptureFolderError
                        ? "정리할 폴더를 열 수 없습니다. 폴더를 다시 골라 주세요." : error.localizedDescription
                }
            }
            // 멈춘 뒤에 새 작업이 시작되었으면 그 작업의 상태를 지우지 않는다.
            guard !Task.isCancelled || fileTask?.isCancelled == true else { return }
            fileTask = nil
            fileStatus = nil
        }
    }

    private func proposeFiles(while mayContinue: @MainActor () -> Bool) async throws {
        let list = try await tidyFolder.use(Self.tidyID) { try TidyFolder.list($0, now: .now) }
        try Task.checkCancellation()
        tidySubfolders = list.folders
        let kept = library.keepingFiles(present: list.files, now: .now)
        if kept != library { commit(kept) }
        let names = list.files.filter { library.needsProposal($0.key, stamp: $0.value) }.keys.sorted()
        uncheckedFileCount = names.count
        let namer = FileNamer(model: engine)
        for name in names {
            guard let stamp = list.files[name], library.waitingFiles.count < Self.maxWaitingFiles, mayContinue() else { return }
            fileStatus = "파일 살펴보는 중… \(name)"
            // 읽을 수 없는 파일은 이름과 종류만 보고 제안한다.
            let text = try await tidyFolder.use(Self.tidyID) { try? await AttachmentReader.text(of: $0.appending(path: name)) }
            try Task.checkCancellation()
            let proposal = try await namer.propose(name: name, stamp: stamp, text: text, folders: list.folders)
            // 살펴보는 동안 사라지거나 바뀐 파일은 다음에 다시 본다.
            let current = try await tidyFolder.use(Self.tidyID) { try TidyFolder.list($0, now: .now) }
            try Task.checkCancellation()
            if current.files[name] == stamp { commit(library.adding(proposal)) }
            uncheckedFileCount -= 1
        }
    }

    func moveFile(_ file: FileProposal, as name: String, into folder: String) {
        change(file, from: { $0 == .pending }) { root in
            .moved(to: try TidyFolder.move(file, as: name, into: folder, root: root), at: .now)
        }
    }

    func moveFileBack(_ file: FileProposal) {
        guard case .moved(let path, _) = file.status else { return }
        change(file, from: { $0 == file.status }) { root in
            try TidyFolder.moveBack(file, from: path, root: root)
            return .dismissed
        }
    }

    func keepFile(_ file: FileProposal) { commit(library.settlingFile(file.id, as: .dismissed)) }

    private func change(
        _ file: FileProposal, from isExpected: (FileProposal.Status) -> Bool,
        _ work: @escaping @Sendable (URL) throws -> FileProposal.Status
    ) {
        guard !movingFiles.contains(file.id), let current = library.files.first(where: { $0.id == file.id }),
            isExpected(current.status)
        else { return }
        movingFiles.insert(file.id)
        Task {
            do {
                commit(library.settlingFile(file.id, as: try await tidyFolder.use(Self.tidyID) { try work($0) }))
            } catch {
                notice = error is CaptureFolderError ? "정리할 폴더를 열 수 없습니다. 폴더를 다시 골라 주세요." : error.localizedDescription
            }
            movingFiles.remove(file.id)
        }
    }

    // MARK: 채팅에 놓은 파일

    func answerAboutAttachment(_ file: URL, request: String, chatID: UUID) async throws -> ChatMessage.Content {
        let isAudio = AudioTranscriber.isAudio(file)
        setStatus(isAudio ? "음성을 받아쓰는 중…" : "문서를 읽는 중…", chatID: chatID)
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        let text = if isAudio {
            try await AudioTranscriber.text(of: file) { done in
                await self.setStatus("음성을 받아쓰는 중… \(Int(done * 100))%", chatID: chatID)
            }
        } else {
            try await AttachmentReader.text(of: file)
        }
        try Task.checkCancellation()
        if isAudio, MemoOrganizer.handles(request) {
            let recordedAt = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
            // 받아쓰기는 오래 걸리므로, 정리하다 멈춰도 받아쓴 글은 채팅에 남긴다.
            let name = file.lastPathComponent
            show(.memo(VoiceMemo(name: name, transcript: text, isPartial: true)), status: "음성 메모를 정리하는 중…", chatID: chatID)
            return .memo(try await MemoOrganizer(model: engine, calendar: calendar).organize(
                text, name: name, recordedAt: recordedAt
            ) { part, count in
                await self.setStatus("음성 메모를 정리하는 중… \(part)/\(count)", chatID: chatID)
            })
        }
        return try await AttachmentReader(model: engine).answer(request, text: text, name: file.lastPathComponent) { status in
            await self.setStatus(status, chatID: chatID)
        } onText: { content in
            await self.show(content, status: "답을 쓰는 중…", chatID: chatID)
        }
    }
}
