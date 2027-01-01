import Darwin
import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import OrchestrAICore

public enum ModelError: LocalizedError {
    case notInstalled(URL)

    public var errorDescription: String? {
        switch self {
        case .notInstalled(let folder):
            "Gemma 4 모델이 없습니다. scripts/download-model.sh를 실행해 주세요.\n위치: \(folder.path)"
        }
    }
}

/// Runs Gemma 4 inside the app. The model loads on first use and is released after a quiet period.
public actor GemmaEngine: OrchestrAICore.LanguageModel {
    private static let idleTimeout: Duration = .seconds(300)
    private let folder: URL
    private var loading: Task<ModelContainer, Error>?
    private var unloading: Task<Void, Never>?
    private var activeRequests = 0

    public init(folder: URL = GemmaEngine.defaultFolder) {
        self.folder = folder
    }

    /// The real home folder, not the sandbox container that FileManager reports.
    public static var defaultFolder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home)
            .appending(path: "Library/Application Support/OrchestrAI/Models/gemma-4-12B-it-4bit")
    }

    public func respond(instructions: String, prompt: String, maxTokens: Int) async throws -> String {
        unloading?.cancel()
        activeRequests += 1
        defer {
            activeRequests -= 1
            scheduleUnload()
        }
        let session = ChatSession(
            try await container(),
            instructions: instructions,
            generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0))
        do {
            let output = try await session.respond(to: prompt)
            await session.synchronize()
            return output
        } catch {
            // Wait for the cancelled generation to leave the GPU before the next one starts.
            await session.synchronize()
            throw error
        }
    }

    private func container() async throws -> ModelContainer {
        if let loading { return try await loading.value }
        let folder = folder
        guard FileManager.default.fileExists(atPath: folder.appending(path: "config.json").path) else {
            throw ModelError.notInstalled(folder)
        }
        let task = Task { try await LLMModelFactory.shared.loadContainer(from: folder, using: LocalTokenizerLoader()) }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }

    private func scheduleUnload() {
        guard activeRequests == 0 else { return }
        unloading?.cancel()
        unloading = Task { [weak self] in
            do { try await Task.sleep(for: Self.idleTimeout) } catch { return }
            await self?.unload()
        }
    }

    private func unload() {
        guard activeRequests == 0 else { return }
        loading = nil
        Memory.clearCache()
    }
}
