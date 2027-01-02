import OrchestrAICore
import SwiftUI

/// 공장의 지금 모습을 그린다. 일하는 동안에만 움직인다.
struct FactoryView: View {
    private static let frameRate = 16.0
    let pixelSize: CGFloat
    let isWorking: Bool
    /// 사용자의 확인을 기다리는 일의 수.
    var waiting = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion || !isWorking {
                scene(at: 0)
            } else {
                TimelineView(.periodic(from: .now, by: 1 / Self.frameRate)) { timeline in
                    scene(at: Int(timeline.date.timeIntervalSinceReferenceDate * Self.frameRate) % FactoryScene.loopLength)
                }
            }
        }
        .frame(width: CGFloat(FactoryScene.width) * pixelSize, height: CGFloat(FactoryScene.height) * pixelSize)
        .accessibilityHidden(true)
    }

    private func scene(at tick: Int) -> some View {
        Canvas { context, _ in
            for block in FactoryScene.blocks(at: tick, isWorking: isWorking, waiting: waiting) {
                let rect = CGRect(
                    x: CGFloat(block.x) * pixelSize, y: CGFloat(block.y) * pixelSize,
                    width: CGFloat(block.width) * pixelSize, height: CGFloat(block.height) * pixelSize)
                context.fill(Path(rect), with: .color(Theme.color(for: block.tone)), style: FillStyle(antialiased: false))
            }
        }
    }
}
