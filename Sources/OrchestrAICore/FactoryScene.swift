import Foundation

/// A looping pixel-art factory, described as colored blocks on a small grid.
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

    public static func blocks(at tick: Int) -> [Block] {
        smoke(tick) + building(tick) + gear(tick) + belt(tick) + items(tick) + press(tick) + crate(tick)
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

    /// The head reaches its lowest point as an item passes under it.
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

    private static func crate(_ tick: Int) -> [Block] {
        [
            Block(104, 24, 14, 18, .wall), Block(104, 24, 14, 2, .steel), Block(104, 40, 14, 2, .wallDark),
            Block(109, 30, 4, 4, tick / 6 % 2 == 0 ? .lamp : .lampDim),
        ]
    }
}

infix operator %% : MultiplicationPrecedence

/// A remainder that is never negative.
private func %% (value: Int, modulus: Int) -> Int {
    (value % modulus + modulus) % modulus
}
