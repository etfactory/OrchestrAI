import Foundation

/// 앱이 플러그인 도우미와 대화하는 방법. 플러그인 설명서와 날씨 지역, 언론사 이름만 넘길 수 있고, 메일이나 채팅을 넘길 자리는 없다.
@objc public protocol PageReading {
    /// 읽은 글과 사진을 `PageContent` JSON으로 답하거나, 무엇이 잘못되었는지 설명한다.
    func readPage(manifest: Data, reply: @escaping @Sendable (Data?, String?) -> Void)
    /// `OutsideRequest`를 받아 날씨와 헤드라인을 `OutsideReport` JSON으로 답한다.
    func readOutside(request: Data, reply: @escaping @Sendable (Data?, String?) -> Void)
}

public enum PageReader {
    public static let serviceName = "local.orchestrai.app.PluginReader"
}
