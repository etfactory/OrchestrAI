import AppKit
import UniformTypeIdentifiers

/// 사용자가 고른 파일과 폴더만 앱이 열 수 있다.
@MainActor
func chooseFile(_ type: UTType, message: String = "") -> URL? {
    let panel = NSOpenPanel()
    panel.message = message
    panel.canChooseDirectories = type == .folder
    panel.canChooseFiles = type != .folder
    panel.canCreateDirectories = type == .folder
    panel.allowedContentTypes = [type]
    return panel.runModal() == .OK ? panel.url : nil
}

@MainActor
func chooseSaveLocation(_ type: UTType, name: String) async -> URL? {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    panel.canCreateDirectories = true
    panel.allowedContentTypes = [type]
    // 진행 중인 작업 안에서 부르므로, 고르는 동안 다른 일이 멈추지 않게 기다린다.
    return await panel.begin() == .OK ? panel.url : nil
}
