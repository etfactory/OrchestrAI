import SwiftUI

/// 흰색 글자 로고. 이미지가 없으면 일반 글자로 보여 준다.
struct LogoView: View {
    private static let image = Bundle.main.url(forResource: "Logo", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    let height: CGFloat

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(height: height)
                .accessibilityLabel("OrchestrAI")
        } else {
            Text("OrchestrAI").font(.title2.weight(.semibold))
        }
    }
}
