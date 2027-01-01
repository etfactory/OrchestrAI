import OrchestrAICore
import SwiftUI

/// 공장 장면을 재생한다. 모델이 일하는 동안에는 더 빠르게 움직인다.
struct FactoryView: View {
    private static let idleFrameRate = 6.0
    private static let busyFrameRate = 16.0
    let pixelSize: CGFloat
    var isBusy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    /// 사용자가 다른 앱을 쓰는 동안은 쉰다. 단, OrchestrAI가 일하는 중이면 계속 움직인다.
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
