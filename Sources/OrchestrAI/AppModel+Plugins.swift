import AppKit
import OrchestrAICore
import OrchestrAILLM

/// 플러그인을 추가하고, 켜진 플러그인의 페이지를 하루에 한 번 읽는다.
extension AppModel {
    /// 이 Mac의 플러그인 폴더에 둔 파일과 앱에 들어 있는 예제. 읽지 못한 파일은 이유를 알린다.
    static func availablePlugins() -> (plugins: [PluginManifest], problems: [String]) {
        let folders = [GemmaEngine.supportFolder, Bundle.main.resourceURL].compactMap { $0?.appending(path: "Plugins") }
        // 플러그인 폴더는 만들지 않아도 되므로, 없으면 빈 것으로 본다.
        let files = folders
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "json" }
        return files.reduce(into: ([], [])) { found, file in
            do {
                let plugin = try PluginManifest(json: Data(contentsOf: file))
                if !found.plugins.contains(where: { $0.id == plugin.id }) { found.plugins.append(plugin) }
            } catch {
                found.problems.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    var activePlugins: [InstalledPlugin] { library.plugins.filter(\.isOn) }

    func installPlugin(_ manifest: PluginManifest) {
        commit(library.installing(manifest))
        refreshPlugin(manifest)
    }

    func removePlugin(_ id: String) {
        commit(library.removingPlugin(id))
        captureFolders.forget(id)
    }

    func setCaptureFolder(_ folder: URL, for id: String) {
        do { try captureFolders.choose(folder, for: id) } catch { notice = error.localizedDescription }
    }

    func switchPlugin(_ id: String, on isOn: Bool) {
        commit(library.switchingPlugin(id, on: isOn))
        refreshDuePlugins()
    }

    func refreshDuePlugins() {
        library.pluginsToRefresh(at: .now, minuteOfDay: alerts.pluginMinute, calendar: calendar).forEach { refreshPlugin($0.manifest) }
    }

    func refreshPlugin(_ manifest: PluginManifest) {
        guard !refreshingPlugins.contains(manifest.id) else { return }
        refreshingPlugins = refreshingPlugins.union([manifest.id])
        readPageInTurn { [self] in
            let result = await fetch(manifest)
            refreshingPlugins = refreshingPlugins.subtracting([manifest.id])
            if let result { commit(library.recording(result, for: manifest, now: .now)) }
            // 읽는 동안 새것으로 바꾼 플러그인은 이제 읽는다.
            refreshDuePlugins()
        }
    }

    /// 한 페이지가 멈춰 도우미가 끝나도 다른 읽기가 함께 끊기지 않도록 차례로 읽는다.
    func readPageInTurn(_ work: @escaping @MainActor () async -> Void) {
        pageQueue = Task { [previous = pageQueue] in
            await previous?.value
            await work()
        }
    }

    /// 읽은 날의 사진 폴더를 Finder에서 보여 준다.
    func showImages(of plugin: InstalledPlugin) async throws {
        guard let date = plugin.fetchedAt else { return }
        let calendar = calendar
        try await captureFolders.use(plugin.id) { root in
            let folder = PageContent.imageFolder(in: root, date: date, calendar: calendar)
            guard FileManager.default.fileExists(atPath: folder.path) else { throw CaptureFolderError.noImages }
            await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        }
    }

    private func isActive(_ manifest: PluginManifest) -> Bool { activePlugins.contains { $0.manifest == manifest } }

    /// 읽는 동안 지우거나 끄거나 바꾼 플러그인이면 아무것도 저장하지 않고 nil을 돌려준다.
    private func fetch(_ manifest: PluginManifest) async -> Result<[String: String], InstalledPlugin.Failure>? {
        guard isActive(manifest) else { return nil }
        do {
            // 저장할 곳이 없으면 페이지를 열기 전에 알린다.
            if manifest.hasCaptures { try await captureFolders.use(manifest.id) { _ in } }
            let content = try await Self.read(manifest)
            guard isActive(manifest) else { return nil }
            if manifest.hasCaptures {
                let calendar = calendar
                try await captureFolders.use(manifest.id) { root in
                    try await Self.save(
                        content, to: PageContent.imageFolder(in: root, date: .now, calendar: calendar))
                }
            }
            return .success(content.values)
        } catch {
            return .failure(Self.pageFailure(error))
        }
    }

    nonisolated static func pageFailure(_ error: any Error) -> InstalledPlugin.Failure {
        guard let failure = error as? HelperConnection.Failure else { return .init(reason: error.localizedDescription) }
        return .init(reason: failure.isDisconnected ? "페이지가 응답하지 않아 멈췄습니다." : failure.detail)
    }

    /// 사진이 커도 화면이 멈추지 않도록 다른 스레드에서 쓴다.
    @concurrent
    private static func save(_ content: PageContent, to folder: URL) async throws { try content.saveImages(to: folder) }

    @concurrent
    static func read(_ manifest: PluginManifest) async throws -> PageContent {
        let request = try JSONEncoder().encode(manifest)
        let reply = try await pageHelper { $0.readPage(manifest: request, reply: $1) }
        return try JSONDecoder().decode(PageContent.self, from: reply)
    }

    @concurrent
    static func pageHelper(
        _ ask: @Sendable (any PageReading, @escaping HelperConnection.Reply) -> Void
    ) async throws -> Data {
        try await HelperConnection.request(
            PageReader.serviceName, interface: { NSXPCInterface(with: PageReading.self) }, as: PageReading.self, ask: ask)
    }
}
