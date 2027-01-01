import AppKit
import OrchestrAICore
import SwiftUI

/// 승인함에 보이는 플러그인의 내용.
struct PluginCard: View {
    private static let bodyLines = 3
    let model: AppModel
    let plugin: InstalledPlugin
    @State private var copiedText: String?

    private var manifest: PluginManifest { plugin.manifest }
    private var copyText: String? { plugin.values.flatMap(manifest.copyText) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(manifest.name).font(.caption.bold()).foregroundStyle(Theme.accent)
            // 내용이 늦게 도착해도 아래 카드가 밀리지 않도록 줄 수를 고정한다.
            Text(plugin.values.map(manifest.cardTitle) ?? " ").font(.headline).lineLimit(1)
            // 빈 글은 자리를 차지하지 않아 빈칸을 쓴다.
            Text(plugin.values.map(manifest.cardBody) ?? " ").lineLimit(Self.bodyLines, reservesSpace: true)
            PluginStatus(model: model, plugin: plugin).lineLimit(2, reservesSpace: true).help(plugin.problem ?? "")
            HStack {
                if manifest.hasCopy {
                    Button(copiedText != nil && copiedText == copyText ? "복사했습니다" : "복사") {
                        guard let copyText else { return }
                        NSPasteboard.general.copy(copyText)
                        copiedText = copyText
                    }
                    .disabled(copyText == nil)
                }
                if manifest.hasCaptures { Button("사진 보기", action: showImages).disabled(plugin.fetchedAt == nil) }
                Button("사이트 열기") { NSWorkspace.shared.open(manifest.url) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func showImages() {
        Task {
            do { try await model.showImages(of: plugin) } catch { model.notice = error.localizedDescription }
        }
    }
}

extension NSPasteboard {
    func copy(_ text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}
