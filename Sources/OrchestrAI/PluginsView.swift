import OrchestrAICore
import SwiftUI
import UniformTypeIdentifiers

/// 플러그인을 추가하고 켜고 끄는 화면.
struct PluginsView: View {
    private static let maxWidth: CGFloat = 680
    let model: AppModel
    /// 연결할 사이트를 확인받는 중인 플러그인.
    @State private var candidate: PluginManifest?

    @State private var available: [PluginManifest] = []
    @State private var problems: [String] = []
    /// 파일을 고쳤으면 이미 추가한 플러그인도 다시 보여 준다.
    private var addable: [PluginManifest] {
        available.filter { plugin in !model.library.plugins.contains { $0.manifest == plugin } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("플러그인").font(.title2.weight(.semibold))
                    Spacer()
                    Button("파일에서 추가…") { if let file = chooseFile(.json) { open(file) } }
                }
                Text("웹페이지에서 정해진 글만 읽어 승인함에 카드로 보여 줍니다. 메일과 채팅은 플러그인에 넘기지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("매일 가져오는 시각")
                    Spacer()
                    MinutePicker(title: "매일 가져오는 시각", calendar: model.calendar, minute: Binding(
                        get: { model.alerts.pluginMinute }, set: { model.alerts.pluginMinute = $0 }))
                }
                .help("그 시각에 Mac이 잠들어 있으면 깨어난 뒤에 가져옵니다")
                if model.library.plugins.isEmpty {
                    Text("추가한 플러그인이 없습니다.").foregroundStyle(.secondary)
                }
                ForEach(model.library.plugins) { PluginRow(model: model, plugin: $0) }
                if !addable.isEmpty {
                    Text("추가할 수 있는 플러그인").font(.headline).foregroundStyle(.secondary)
                    ForEach(addable) { plugin in
                        HStack {
                            PluginSummary(manifest: plugin)
                            Spacer()
                            Button(known(plugin) == nil ? "추가" : "바꾸기") { candidate = plugin }
                        }
                        .card()
                    }
                }
                ForEach(problems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .onAppear { (available, problems) = AppModel.availablePlugins() }
        .confirmationDialog(
            "이 플러그인을 추가할까요?", isPresented: isPresented($candidate), presenting: candidate
        ) { manifest in
            Button("추가") { Task { add(manifest) } }
        } message: { manifest in
            Text("‘\(manifest.name)’은 하루에 한 번 \(manifest.host)에 연결합니다.\(replaceNote(manifest))")
        }
    }

    /// 취소해도 플러그인은 추가하고, 폴더는 카드에서 나중에 고르게 한다.
    private func add(_ manifest: PluginManifest) {
        if manifest.hasCaptures, model.captureFolders.paths[manifest.id] == nil,
            let folder = chooseFile(.folder, message: folderMessage(manifest)) {
            model.setCaptureFolder(folder, for: manifest.id)
        }
        model.installPlugin(manifest)
    }

    private func replaceNote(_ manifest: PluginManifest) -> String {
        known(manifest).map { " 지금 있는 ‘\($0.manifest.name)’을 대신합니다." } ?? ""
    }

    private func known(_ manifest: PluginManifest) -> InstalledPlugin? {
        model.library.plugins.first { $0.id == manifest.id }
    }

    private func open(_ file: URL) {
        do {
            candidate = try PluginManifest(json: Data(contentsOf: file))
        } catch {
            model.notice = error.localizedDescription
        }
    }
}

@MainActor
private func chooseFile(_ type: UTType, message: String = "") -> URL? {
    let panel = NSOpenPanel()
    panel.message = message
    panel.canChooseDirectories = type == .folder
    panel.canChooseFiles = type != .folder
    panel.canCreateDirectories = type == .folder
    panel.allowedContentTypes = [type]
    return panel.runModal() == .OK ? panel.url : nil
}

private struct CaptureFolderRow: View {
    let model: AppModel
    let plugin: InstalledPlugin

    var body: some View {
        HStack {
            Text("사진 저장 폴더")
            Spacer()
            Text(model.captureFolders.paths[plugin.id] ?? "고르지 않음")
                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Button("고르기…", action: choose)
        }
    }

    private func choose() {
        guard let folder = chooseFile(.folder, message: folderMessage(plugin.manifest)) else { return }
        model.setCaptureFolder(folder, for: plugin.id)
        // 오늘 사진도 새 폴더에 바로 저장한다.
        model.refreshPlugin(plugin.manifest)
    }
}

private func folderMessage(_ manifest: PluginManifest) -> String { "‘\(manifest.name)’의 사진을 저장할 폴더를 골라 주세요." }

private struct PluginSummary: View {
    let manifest: PluginManifest

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(manifest.name).font(.headline)
            if let about = manifest.about { Text(about).fixedSize(horizontal: false, vertical: true) }
            Text("연결하는 곳: \(manifest.host)").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct PluginRow: View {
    let model: AppModel
    let plugin: InstalledPlugin

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                PluginSummary(manifest: plugin.manifest)
                Spacer()
                Toggle(plugin.manifest.name, isOn: Binding(
                    get: { plugin.isOn }, set: { model.switchPlugin(plugin.id, on: $0) }))
                    .toggleStyle(.switch).labelsHidden()
            }
            if plugin.manifest.hasCaptures { CaptureFolderRow(model: model, plugin: plugin) }
            PluginStatus(model: model, plugin: plugin)
            HStack {
                Button("새로 고침") { model.refreshPlugin(plugin.manifest) }
                    .disabled(!plugin.isOn || model.refreshingPlugins.contains(plugin.id))
                Button("삭제", role: .destructive) { model.removePlugin(plugin.id) }
            }
        }
        .card()
    }
}

/// 마지막으로 읽은 시각이나 문제.
struct PluginStatus: View {
    let model: AppModel
    let plugin: InstalledPlugin

    private var text: String {
        if model.refreshingPlugins.contains(plugin.id) { return "가져오는 중…" }
        if let problem = plugin.problem { return problem }
        return plugin.fetchedAt.map { "\($0.formatted(date: .abbreviated, time: .shortened))에 가져옴" } ?? "아직 가져오지 않았습니다"
    }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(plugin.problem == nil ? Color.secondary : .red)
    }
}
