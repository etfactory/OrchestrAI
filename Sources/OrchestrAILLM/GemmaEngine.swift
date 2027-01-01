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

/// 답 하나에 걸린 시간의 내역.
public struct GenerationTiming: Sendable {
    public let cachedTokens: Int
    public let readTokens: Int
    public let readSeconds: TimeInterval
    public let writtenTokens: Int
    public let writeSeconds: TimeInterval
}

/// 앱 안에서 Gemma 4를 실행한다. 처음 쓸 때 모델을 불러오고, 한동안 쓰지 않으면 내려놓는다.
public actor GemmaEngine: OrchestrAICore.LanguageModel {
    private static let idleTimeout: Duration = .seconds(300)
    /// 요청, 답변, 오늘과 어제 받은 메일, 보낸 메일, 그리고 답장 초안.
    private static let maxPrimedSessions = 6
    private let folder: URL
    private let onTiming: (@Sendable (GenerationTiming) -> Void)?
    /// 지시문만 읽어 둔 세션. 가장 새것이 마지막에 온다.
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

    /// 모델과 내 플러그인을 두는 곳. FileManager가 알려 주는 샌드박스 폴더가 아닌 실제 홈 폴더에 있다.
    public static var supportFolder: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appending(path: "Library/Application Support/OrchestrAI")
    }

    public static var defaultFolder: URL { supportFolder.appending(path: "Models/gemma-4-12B-it-4bit") }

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
            // 취소한 작업이 GPU에서 완전히 빠진 뒤에 다음 작업을 시작하게 한다.
            await session.synchronize()
            throw error
        }
    }

    /// 지시문을 읽는 시간이 대부분의 답보다 길어서, 한 번만 읽고 그 뒤에는 복사해 쓴다.
    /// 복사본에는 이전 요청이 없다. 처음부터 똑같은 글만 다시 쓴다.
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
