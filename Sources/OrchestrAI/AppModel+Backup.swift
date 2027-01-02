import Foundation
import OrchestrAICore
import UniformTypeIdentifiers

enum BackupPrompt {
    case export
    case restore(Data, savedAt: Date?)
}

enum BackupError: LocalizedError {
    case busy, nothingSaved, changedOnDisk

    var errorDescription: String? {
        switch self {
        case .busy: "지금 하는 일이 끝난 뒤에 다시 눌러 주세요."
        case .nothingSaved: "저장된 대화를 열지 못해 백업을 만들 수 없습니다."
        case .changedOnDisk: "백업 파일을 저장했지만 다시 읽은 내용이 다릅니다. 다른 곳에 저장해 주세요."
        }
    }
}

/// 암호로 잠근 백업 파일을 만들고 되살린다.
extension AppModel {
    private static let backupType = UTType(filenameExtension: LibraryBackup.fileExtension) ?? .data

    func startExport() {
        // 열지 못한 대화 대신 빈 기록을 백업하지 않는다.
        guard storageProblem == nil else { return notice = BackupError.nothingSaved.localizedDescription }
        backupPrompt = .export
    }

    func startRestore() {
        guard let file = chooseFile(Self.backupType, message: "되살릴 백업 파일을 골라 주세요.") else { return }
        do {
            let data = try Data(contentsOf: file)
            guard LibraryBackup.isBackup(data) else { throw LibraryBackupError.notBackup }
            backupPrompt = .restore(data, savedAt: try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        } catch {
            notice = error.localizedDescription
        }
    }

    /// 저장한 파일을 돌려준다. 저장할 곳을 고르지 않으면 nil.
    func exportBackup(password: String) async throws -> URL? {
        let data = try await Self.makeBackup(library, password: password)
        let day = Date.now.numericDay(calendar: calendar)
        guard let file = await chooseSaveLocation(Self.backupType, name: "OrchestrAI 백업 \(day)") else { return nil }
        try data.write(to: file, options: .atomic)
        guard try Data(contentsOf: file) == data else { throw BackupError.changedOnDisk }
        return file
    }

    // 암호로 열쇠를 만드는 일은 일부러 느리므로 화면이 멈추지 않게 다른 스레드에서 한다.
    @concurrent
    private static func makeBackup(_ library: ChatLibrary, password: String) async throws -> Data {
        try LibraryBackup.make(library, password: password)
    }

    @concurrent
    static func openBackup(_ data: Data, password: String) async throws -> ChatLibrary {
        try LibraryBackup.open(data, password: password)
    }
}
