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

/// Where the time of one answer went.
public struct GenerationTiming: Sendable {
    public let cachedTokens: Int
    public let readTokens: Int
    public let readSeconds: TimeInterval
    public let writtenTokens: Int
    public let writeSeconds: TimeInterval
}

/// Runs Gemma 4 inside the app. The model loads on first use and is released after a quiet period.
public actor GemmaEngine: OrchestrAICore.LanguageModel {
    private static let idleTimeout: Duration = .seconds(300)
    /// Requests, replies, and mail from today and yesterday.
    private static let maxPrimedSessions = 4
    private let folder: URL
    private let onTiming: (@Sendable (GenerationTiming) -> Void)?
    /// Sessions that have read their instructions and nothing else, newest last.
    private var primed: [(instructions: String, session: ChatSession)] = []
    private var loading: Task<ModelContainer, Error>?
    private var unloading: Task<Void, Never>?
    private var activeRequests = 0

    public init(
        folder: URL = GemmaEngine.defaultFolder, onTiming: (@Sendable (GenerationTiming) -> Void)? = nil
    ) {
        self.folder = folder
        self.onTiming = onTiming
    }

    /// The real home folder, not the sandbox container that FileManager reports.
    public static var defaultFolder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home)
            .appending(path: "Library/Application Support/OrchestrAI/Models/gemma-4-12B-it-4bit")
    }

    public func respond(
        instructions: String, prompt: String, maxTokens: Int, onText: @Sendable (String) async -> Void
    ) async throws -> String {
        unloading?.cancel()
        activeRequests += 1
        defer {
            activeRequests -= 1
            scheduleUnload()
        }
        let session = try await primedSession(for: instructions).fork(history: [])
        session.generateParameters = GenerateParameters(maxTokens: maxTokens, temperature: 0)
        do {
            var output = ""
            for try await item in session.streamDetails(to: prompt) {
                if let chunk = item.chunk {
                    output += chunk
                    await onText(output)
                }
                if let info = item.info { report(info) }
            }
            await session.synchronize()
            return output
        } catch {
            // Wait for the cancelled generation to leave the GPU before the next one starts.
            await session.synchronize()
            throw error
        }
    }

    /// Reading the instructions takes longer than most answers, so each one is read once and then copied.
    /// The copy holds no earlier request: only text that is identical from the start is reused.
    private func primedSession(for instructions: String) async throws -> ChatSession {
        if let known = primed.first(where: { $0.instructions == instructions }) { return known.session }
        let session = ChatSession(
            try await container(), instructions: instructions,
            generateParameters: GenerateParameters(maxTokens: 1, temperature: 0))
        do {
            _ = try await session.respond(to: "-")
            await session.synchronize()
            try Task.checkCancellation()
        } catch {
            await session.synchronize()
            throw error
        }
        primed = (primed + [(instructions, session)]).suffix(Self.maxPrimedSessions)
        return session
    }

    private func report(_ info: GenerateCompletionInfo) {
        onTiming?(GenerationTiming(
            cachedTokens: info.cachedPromptTokenCount, readTokens: info.promptTokenCount, readSeconds: info.promptTime,
            writtenTokens: info.generationTokenCount, writeSeconds: info.generateTime))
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
        primed = []
        Memory.clearCache()
    }
}
