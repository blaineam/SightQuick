import SwiftUI

/// How a screen divides its canvas. Phone layouts are tall single columns; on a
/// wide, landscape canvas (an iPhone Duo's opened inner panel, an iPad held
/// sideways) a single column strands the content in a sea of empty field and
/// pushes it below the fold. Wide canvases get two columns instead:
/// information on the left, the controls you touch on the right.
///
/// Decided from the size the screen is actually given, not the size class — the
/// Duo's inner panel, a Mac window, and an iPad in Split View all report
/// `.regular` while being very different shapes.
enum WideLayout {
    /// Landscape enough, and big enough, for two columns. 1.25 keeps squarish
    /// canvases stacked; the floors stop a phone on its side from being split
    /// into columns too narrow to use.
    static func isWide(_ size: CGSize) -> Bool {
        size.width >= size.height * 1.25 && size.height >= 400 && size.width >= 600
    }

    /// Width cap for single-column screens (Settings, Credits) on wide canvases.
    static let singleColumnCap: CGFloat = 600
}

extension View {
    /// On a wide canvas, caps this single-column screen to a centered readable
    /// width over a full-bleed background; stacked canvases are untouched. Only
    /// the background ignores the safe area — the content stays inside it.
    func cappedWhenWide(background: Color) -> some View {
        modifier(CappedWhenWide(background: background))
    }
}

private struct CappedWhenWide: ViewModifier {
    let background: Color

    func body(content: Content) -> some View {
        GeometryReader { geo in
            if WideLayout.isWide(geo.size) {
                ZStack {
                    background.ignoresSafeArea()
                    content
                        .frame(width: min(WideLayout.singleColumnCap, geo.size.width))
                        .frame(maxWidth: .infinity)
                }
            } else {
                content
            }
        }
    }
}
