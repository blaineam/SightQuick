import Testing
import CoreGraphics
@testable import SightQuick

@Suite("WideLayout")
struct WideLayoutTests {
    @Test("Duo opened inner panel is wide")
    func duoInner() { #expect(WideLayout.isWide(CGSize(width: 951, height: 669))) }

    @Test("Duo folded cover and phones stay stacked")
    func stacked() {
        #expect(!WideLayout.isWide(CGSize(width: 466, height: 678)))
        #expect(!WideLayout.isWide(CGSize(width: 393, height: 852)))
        #expect(!WideLayout.isWide(CGSize(width: 440, height: 956)))
    }

    @Test("iPad landscape is wide, portrait is not")
    func ipad() {
        #expect(WideLayout.isWide(CGSize(width: 1194, height: 790)))
        #expect(WideLayout.isWide(CGSize(width: 1366, height: 1024 - 40)))
        #expect(!WideLayout.isWide(CGSize(width: 834, height: 1194)))
    }

    @Test("Phone on its side is too short for two columns")
    func phoneLandscape() {
        #expect(!WideLayout.isWide(CGSize(width: 852, height: 393)))
    }

    @Test("Squarish canvases stay stacked")
    func squarish() {
        #expect(!WideLayout.isWide(CGSize(width: 820, height: 700)))
        #expect(WideLayout.isWide(CGSize(width: 875, height: 700)))
    }
}
