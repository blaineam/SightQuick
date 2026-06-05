import SwiftUI

extension Color {
    /// SightQuick brand orange.
    static let sqOrange = Color(red: 0.93, green: 0.42, blue: 0.10)
    static let sqInk = Color(red: 0.10, green: 0.11, blue: 0.13)
}

extension ShapeStyle where Self == Color {
    static var sqOrange: Color { .sqOrange }
}

/// A rounded, material card used throughout the app.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    func sqCard() -> some View { modifier(CardBackground()) }
}
