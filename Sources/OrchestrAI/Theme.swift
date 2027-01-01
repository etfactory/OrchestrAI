import OrchestrAICore
import SwiftUI

enum Theme {
    static let background = Color(red: 0.055, green: 0.055, blue: 0.06)
    static let sidebar = Color(red: 0.1, green: 0.105, blue: 0.11)
    static let surface = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let accent = Color(red: 1.0, green: 0.58, blue: 0.2)

    static func color(for tone: FactoryScene.Tone) -> Color {
        switch tone {
        case .wall: Color(red: 0.24, green: 0.25, blue: 0.29)
        case .wallDark: Color(red: 0.16, green: 0.17, blue: 0.2)
        case .steel: Color(red: 0.56, green: 0.58, blue: 0.63)
        case .steelDark: Color(red: 0.36, green: 0.38, blue: 0.43)
        case .belt: Color(red: 0.19, green: 0.2, blue: 0.23)
        case .window: Color(red: 1.0, green: 0.74, blue: 0.36)
        case .windowDim: Color(red: 0.5, green: 0.34, blue: 0.19)
        case .raw: Color(red: 0.5, green: 0.44, blue: 0.4)
        case .product: accent
        case .productBand: Color(red: 1.0, green: 0.84, blue: 0.56)
        case .lamp: Color(red: 0.45, green: 0.9, blue: 0.62)
        case .lampDim: Color(red: 0.18, green: 0.35, blue: 0.26)
        case .smokeThick: Color(white: 0.55)
        case .smokeMid: Color(white: 0.36)
        case .smokeThin: Color(white: 0.2)
        }
    }
}
