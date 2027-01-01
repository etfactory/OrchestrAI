import OrchestrAICore
import SwiftUI

/// Plays the factory scene. It runs faster while the model is working.
struct FactoryView: View {
    private static let idleFrameRate = 6.0
    private static let busyFrameRate = 16.0
    let pixelSize: CGFloat
    var isBusy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    /// Rests while the user works in another app, unless OrchestrAI is busy.
    private var isPaused: Bool { reduceMotion || (activeState == .inactive && !isBusy) }
    private var frameRate: Double { isBusy ? Self.busyFrameRate : Self.idleFrameRate }

    var body: some View {
        Group {
            if isPaused {
                scene(at: 0)
            } else {
                TimelineView(.periodic(from: .now, by: 1 / frameRate)) { timeline in
                    scene(at: Int(timeline.date.timeIntervalSinceReferenceDate * frameRate) % FactoryScene.loopLength)
                }
            }
        }
        .frame(width: CGFloat(FactoryScene.width) * pixelSize, height: CGFloat(FactoryScene.height) * pixelSize)
        .accessibilityHidden(true)
    }

    private func scene(at tick: Int) -> some View {
        Canvas { context, _ in
            for block in FactoryScene.blocks(at: tick) {
                let rect = CGRect(
                    x: CGFloat(block.x) * pixelSize, y: CGFloat(block.y) * pixelSize,
                    width: CGFloat(block.width) * pixelSize, height: CGFloat(block.height) * pixelSize)
                context.fill(Path(rect), with: .color(Theme.color(for: block.tone)), style: FillStyle(antialiased: false))
            }
        }
    }
}
