import SwiftUI

/// The white wordmark. Falls back to plain text when the image is missing.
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
