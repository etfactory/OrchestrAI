import AppKit
import OrchestrAICore
import WebKit

enum PageError: LocalizedError {
    case timedOut(String)
    case loadFailed(String)
    case captureFailed(String)
    case tooLarge
    case badSelector(String)

    var errorDescription: String? {
        switch self {
        case .timedOut(let target): "페이지에서 기다리던 것이 나타나지 않았습니다: \(target). 사이트가 바뀌었거나 인터넷이 느릴 수 있습니다."
        case .captureFailed(let name): "‘\(name)’ 부분을 사진으로 만들지 못했습니다."
        case .badSelector(let selector): "hide의 선택자(\(selector))가 올바르지 않습니다."
        case .tooLarge: "사진이 너무 큽니다. captures를 줄여 주세요."
        case .loadFailed(let reason): "페이지를 열지 못했습니다. \(reason)"
        }
    }
}

/// 설명서에 적힌 페이지를 열고 정해진 글만 읽는다. 쿠키와 기록은 남기지 않는다.
@MainActor
final class WebPage: NSObject, WKNavigationDelegate {
    /// 단계나 사진 하나마다 기다리는 시간.
    private static let timeout: Duration = .seconds(30)
    /// 지켜보는 페이지에 계속 움직이는 부분이 있으면 이만큼만 기다리고 그때의 글을 쓴다.
    private static let watchTimeout: Duration = .seconds(12)
    private static let pollInterval: Duration = .milliseconds(250)
    /// 이만큼 이어서 같아야 다 바뀐 것으로 본다. 항목마다 따로 불러오는 사이트에서 이전 글을 읽지 않게 한다.
    private static let settledCount = 8
    private static let maxValueLength = 2_000
    private static let maxWatchedLength = 30_000
    private static let minPageHeight: CGFloat = 1_000
    private static let maxPageHeight: CGFloat = 16_000
    private static let captureMargin: CGFloat = 12
    private static let imageWidthScale: CGFloat = 2
    private static let maxTotalBytes = 50_000_000

    private let manifest: PluginManifest
    private var deadline = ContinuousClock.now + WebPage.timeout
    private var isLoaded = false
    private var loadError: String?
    /// 마지막으로 막은 이동. 기다리던 것이 끝내 나타나지 않으면 이것을 이유로 알린다.
    private var blockedMove: String?
    private let view: WKWebView

    init(manifest: PluginManifest) {
        self.manifest = manifest
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: CGFloat(manifest.pageWidth), height: Self.minPageHeight), configuration: configuration)
        super.init()
        view.navigationDelegate = self
    }

    func read() async throws -> PageContent {
        defer { view.stopLoading() }
        view.load(URLRequest(url: manifest.url))
        // 페이지를 열기 전의 빈 화면도 complete라서 주소까지 확인한다.
        try await wait(for: "첫 화면") {
            await self.evaluate("return location.protocol === 'https:' && document.readyState === 'complete'") as? Bool == true
        }
        isLoaded = true
        for step in manifest.steps ?? [] {
            restartClock()
            try await perform(step)
        }
        restartClock()
        let values = try await settledValues(of: manifest.fields)
        var images: [PageContent.Image] = []
        for capture in manifest.captures ?? [] {
            restartClock()
            images.append(try await image(of: capture))
            guard images.reduce(0, { $0 + $1.png.count }) <= Self.maxTotalBytes else { throw PageError.tooLarge }
        }
        return PageContent(values: values, images: images)
    }

    private func restartClock() { deadline = .now + Self.timeout }

    private func image(of capture: PluginManifest.Capture) async throws -> PageContent.Image {
        if let selector = capture.click { try await click(selector) }
        _ = try await settledBox(of: capture)
        let badSelector = await evaluate(
            """
            for (const selector of hidden) {
                try {
                    document.querySelectorAll(selector).forEach((e) => e.style.setProperty('display', 'none', 'important'));
                } catch { return selector; }
            }
            return null;
            """, ["hidden": manifest.hide ?? []]) as? String
        if let badSelector { throw PageError.badSelector(badSelector) }
        // 화면 밖은 그려지지 않으므로, 페이지 전체가 들어가도록 늘린 뒤에 찍는다.
        let height = await evaluate("return document.documentElement.scrollHeight") as? Double ?? 0
        view.setFrameSize(CGSize(width: view.frame.width, height: min(max(height, Self.minPageHeight), Self.maxPageHeight)))
        let box = try await settledBox(of: capture)

        let configuration = WKSnapshotConfiguration()
        configuration.rect = box.insetBy(dx: -Self.captureMargin, dy: -Self.captureMargin).intersection(view.bounds)
        guard !configuration.rect.isEmpty, box.maxY <= view.bounds.maxY + 1 else { throw PageError.captureFailed(capture.name) }
        // 사진의 크기가 연결된 화면의 해상도에 따라 달라지지 않게 한다.
        configuration.snapshotWidth = NSNumber(
            value: configuration.rect.width * Self.imageWidthScale / (NSScreen.main?.backingScaleFactor ?? 1))
        let snapshot = try await view.takeSnapshot(configuration: configuration)
        guard let bitmap = snapshot.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)),
            let png = bitmap.representation(using: .png, properties: [:])
        else { throw PageError.captureFailed(capture.name) }
        return PageContent.Image(name: capture.name, png: png)
    }

    /// 글이 없는 그림도 찍을 수 있도록 글이 아니라 크기로 기다린다. 보이는 그림은 다 불러온 뒤에 찍는다.
    private func settledBox(of capture: PluginManifest.Capture) async throws -> CGRect {
        let state = try await settled(waitingFor: "\(capture.name)(\(capture.element))") {
            let state = await self.evaluate(
                """
                const e = document.querySelector(selector);
                if (!e) return null;
                const images = [e, ...e.querySelectorAll('img')].filter((i) => i.tagName === 'IMG' && i.getClientRects().length);
                // 화면에 들어와야 불러오는 그림도 미리 불러오게 한다.
                images.forEach((i) => { i.loading = 'eager'; });
                const b = e.getBoundingClientRect();
                return b.width && b.height && images.every((i) => i.complete)
                    ? [b.x, b.y, b.width, b.height, e.innerText?.length ?? 0] : null
                """, ["selector": capture.element]) as? [Double]
            return state?.count == 5 ? state : nil
        }
        return CGRect(x: state[0], y: state[1], width: state[2], height: state[3])
    }

    private func click(_ selector: String) async throws {
        try await wait(for: selector) {
            await self.evaluate(
                "const e = document.querySelector(selector); e?.click(); return !!e", ["selector": selector]) as? Bool == true
        }
    }

    /// 처음 내용이 다 도착한 뒤에 누르고, 정해진 곳이 모두 새로 채워질 때까지 기다린다.
    /// 새 글이 이전과 같을 수도 있어서 글을 비교하지 않고 바뀌는 순간을 지켜본다.
    private func click(_ selector: String, refreshing targets: [String]) async throws {
        _ = try await settledValues(of: Dictionary(targets.map { ($0, $0) }) { first, _ in first })
        _ = await evaluate(
            """
            window.waitingTargets = new Set(targets);
            new MutationObserver((records) => {
                for (const target of window.waitingTargets) {
                    const e = document.querySelector(target);
                    if (e && records.some((r) => e.contains(r.target) || [...r.addedNodes].some((n) => n.contains(e))))
                        window.waitingTargets.delete(target);
                }
            }).observe(document, { childList: true, characterData: true, subtree: true });
            """, ["targets": targets])
        restartClock()
        try await click(selector)
        try await wait(for: targets.joined(separator: ", ")) {
            await self.evaluate(
                """
                return window.waitingTargets?.size === 0
                    && targets.every((target) => document.querySelector(target)?.innerText.trim())
                """, ["targets": targets]) as? Bool == true
        }
    }

    private func perform(_ step: PluginManifest.Step) async throws {
        if let selector = step.click {
            guard let refreshes = step.refreshes else { return try await click(selector) }
            try await click(selector, refreshing: refreshes)
        } else if let selector = step.waitFor {
            try await wait(for: selector) {
                await self.evaluate(
                    "const e = document.querySelector(selector); return !!e && e.innerText.includes(text)",
                    ["selector": selector, "text": step.contains ?? ""]) as? Bool == true
            }
        }
    }

    private func settledValues(of fields: [String: String]) async throws -> [String: String] {
        var missing = fields.keys.sorted()
        return try await settled(waitingFor: missing.joined(separator: ", ")) {
            let values = await self.evaluate(
                """
                return Object.fromEntries(Object.entries(fields).map(([name, selector]) =>
                    [name, (document.querySelector(selector)?.innerText ?? "").trim().slice(0, limit)]))
                """, ["fields": fields, "limit": manifest.isWatch ? Self.maxWatchedLength : Self.maxValueLength]) as? [String: String] ?? [:]
            missing = fields.keys.filter { values[$0, default: ""].isEmpty }.sorted()
            return missing.isEmpty ? values : nil
        }
    }

    /// 읽은 것이 한동안 바뀌지 않을 때까지 기다린다. 아직 읽을 수 없으면 nil을 돌려준다.
    private func settled<Value: Equatable>(
        waitingFor target: @autoclosure () -> String, read: () async -> Value?
    ) async throws -> Value {
        var last: Value?
        var sameCount = 0
        let watchDeadline = ContinuousClock.now + Self.watchTimeout
        while true {
            let value = await read()
            sameCount = value != nil && value == last ? sameCount + 1 : 0
            last = value
            if let value, sameCount >= Self.settledCount || (manifest.isWatch && ContinuousClock.now >= watchDeadline) { return value }
            try await pause(waitingFor: target())
        }
    }

    private func wait(for target: String, until isReady: () async -> Bool) async throws {
        while await !isReady() { try await pause(waitingFor: target) }
        if let loadError { throw PageError.loadFailed(loadError) }
    }

    private func pause(waitingFor target: String) async throws {
        if let loadError { throw PageError.loadFailed(loadError) }
        guard ContinuousClock.now < deadline else { throw blockedMove.map(PageError.loadFailed) ?? PageError.timedOut(target) }
        try await Task.sleep(for: Self.pollInterval)
    }

    /// 선택자는 코드에 끼워 넣지 않고 인자로 넘긴다. 페이지를 옮겨 가는 중이면 nil.
    private func evaluate(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? {
        try? await view.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .defaultClient)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        // 페이지 안의 작은 틀은 사이트가 쓰는 대로 두고, 페이지 자체가 다른 곳으로 가는 것만 막는다.
        guard action.targetFrame?.isMainFrame != false else { return .allow }
        if manifest.allowsNavigation(to: action.request.url) { return .allow }
        if action.targetFrame != nil {
            let reason = "사이트가 다른 곳(\(action.request.url?.host() ?? "알 수 없음"))으로 옮겨 가려고 해서 막았습니다. 맞는 곳이면 그 주소를 써 주세요."
            blockedMove = reason
            fail(reason)
        }
        return .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if response.isForMainFrame, let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            fail("사이트가 오류를 돌려주었습니다(\(status)).")
        }
        return response.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        fail(error.localizedDescription)
    }

    /// 첫 화면이 열린 뒤에 막힌 이동은 이미 보이는 내용에 영향을 주지 않는다. 처음 생긴 문제가 진짜 이유다.
    private func fail(_ reason: String) {
        guard !isLoaded, loadError == nil else { return }
        loadError = reason
    }
}
