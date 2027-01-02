import Foundation

/// 지금 상태를 보여 주는 픽셀 공장 그림. 작은 격자 위의 색 블록으로 표현한다.
/// 일할 때만 기계가 돌고, 사용자의 확인을 기다리는 일은 완성품 상자로 쌓인다.
public enum FactoryScene {
    public enum Tone: Sendable {
        case wall, wallDark, steel, steelDark, belt, window, windowDim, raw, product, productBand, lamp, lampDim
        case smokeThick, smokeMid, smokeThin
    }

    public struct Block: Equatable, Sendable {
        public let x, y, width, height: Int
        public let tone: Tone

        init(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ tone: Tone) {
            (self.x, self.y, self.width, self.height, self.tone) = (x, y, width, height, tone)
        }
    }

    public static let width = 120
    public static let height = 44
    public static let loopLength = 48

    private static let beltTop = 35
    private static let beltStart = 46
    private static let beltEnd = 112
    private static let itemSpacing = 24
    private static let pressCenter = 73
    /// 프레스 머리가 가장 높이 올라간 순간.
    private static let restingTick = (pressCenter - 3) - (beltStart - 6) + itemSpacing / 2

    private static let boxesPerRow = 2
    /// 그림에 쌓을 수 있는 상자의 수. 더 많아도 이만큼만 그린다.
    public static let maxStack = 6

    public static func blocks(at tick: Int, isWorking: Bool, waiting: Int) -> [Block] {
        let machines = isWorking
            ? smoke(tick) + building(tick) + gear(tick) + belt(tick) + items(tick) + press(tick)
            : building(0) + gear(0) + belt(0) + press(restingTick)
        return machines + crate(isLit: waiting > 0) + stack(waiting)
    }

    /// 확인을 기다리는 상자를 창고 위에 아래에서부터 쌓는다.
    private static func stack(_ count: Int) -> [Block] {
        (0..<min(max(count, 0), maxStack)).flatMap { index -> [Block] in
            let x = 104 + index % boxesPerRow * 7
            let y = 18 - index / boxesPerRow * 7
            return [Block(x, y, 6, 6, .product), Block(x + 2, y, 2, 6, .productBand)]
        }
    }

    private static func smoke(_ tick: Int) -> [Block] {
        let tones: [Tone] = [.smokeThick, .smokeMid, .smokeThin]
        return [(x: 9, delay: 0), (x: 20, delay: 4)].flatMap { chimney in
            (0..<3).map { puff in
                let age = (tick + chimney.delay + puff * 8) % 24
                let stage = age / 8
                return Block(chimney.x + age / 4, 10 - age / 3, 3 + stage, 2 + stage / 2, tones[stage])
            }
        }
    }

    private static func building(_ tick: Int) -> [Block] {
        let chimneys = [8, 19].flatMap { [Block($0, 12, 5, 12, .steelDark), Block($0 - 1, 12, 7, 2, .steel)] }
        let roof = (0..<4).flatMap { tooth in
            (0..<5).map { step in Block(4 + tooth * 11 + step * 2, 23 - step, 11 - step * 2, 1, .wall) }
        }
        let windows = (0..<4).map { index in
            Block(8 + index * 10, 27, 6, 4, (tick / 12 + index) % 4 == 0 ? .windowDim : .window)
        }
        return chimneys + roof + [Block(4, 24, 44, 18, .wall), Block(4, 40, 44, 2, .wallDark)] + windows
            + [Block(40, 33, 8, 7, .wallDark)]
    }

    private static func gear(_ tick: Int) -> [Block] {
        let (x, y) = (11, 32)
        let teeth = tick / 3 % 2 == 0
            ? [Block(x + 3, y, 2, 8, .steel), Block(x, y + 3, 8, 2, .steel)]
            : [(1, 1), (5, 1), (1, 5), (5, 5)].map { Block(x + $0.0, y + $0.1, 2, 2, .steel) }
        return teeth + [
            Block(x + 2, y + 1, 4, 6, .steel), Block(x + 1, y + 2, 6, 4, .steel), Block(x + 3, y + 3, 2, 2, .wallDark),
        ]
    }

    private static func belt(_ tick: Int) -> [Block] {
        let treads = stride(from: beltStart + tick % 4, to: beltEnd - 1, by: 4).map { Block($0, beltTop + 1, 2, 1, .steel) }
        let legs = [54, 72, 90, 106].map { Block($0, beltTop + 3, 2, 4, .steelDark) }
        return [Block(beltStart, beltTop, beltEnd - beltStart, 3, .belt)] + treads + legs
    }

    private static func items(_ tick: Int) -> [Block] {
        stride(from: beltStart - 6 + tick % itemSpacing, to: beltEnd - 6, by: itemSpacing).flatMap { x -> [Block] in
            x + 3 < pressCenter
                ? [Block(x, beltTop - 4, 6, 4, .raw)]
                : [Block(x, beltTop - 6, 6, 6, .product), Block(x + 2, beltTop - 6, 2, 6, .productBand)]
        }
    }

    /// 물건이 밑을 지날 때 프레스 머리가 가장 낮게 내려온다.
    private static func press(_ tick: Int) -> [Block] {
        let itemOffset = (pressCenter - 3) - (beltStart - 6)
        let distance = abs((tick - itemOffset) %% itemSpacing - itemSpacing / 2)
        let drop = max(0, distance - 6)
        return [
            Block(pressCenter - 9, 14, 18, 3, .steel),
            Block(pressCenter - 9, 17, 2, 18, .steelDark), Block(pressCenter + 7, 17, 2, 18, .steelDark),
            Block(pressCenter - 1, 17, 2, 2 + drop, .steelDark),
            Block(pressCenter - 5, 19 + drop, 10, 4, .steel),
            Block(pressCenter - 1, 12, 2, 2, drop > 0 ? .lamp : .lampDim),
        ]
    }

    private static func crate(isLit: Bool) -> [Block] {
        [
            Block(104, 24, 14, 18, .wall), Block(104, 24, 14, 2, .steel), Block(104, 40, 14, 2, .wallDark),
            Block(109, 30, 4, 4, isLit ? .lamp : .lampDim),
        ]
    }
}

infix operator %% : MultiplicationPrecedence

/// 음수가 되지 않는 나머지.
private func %% (value: Int, modulus: Int) -> Int {
    (value % modulus + modulus) % modulus
}
