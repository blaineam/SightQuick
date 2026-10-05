import Testing
import Foundation
import CoreGraphics
import CryptoKit
@testable import SightKit

/// PDF/preview geometry. A wrong media box means a target that prints at the
/// wrong physical scale — every click it computes would be off.
@Suite("Target generation geometry")
struct GenerationGeometryTests {

    private func pages(_ data: Data) throws -> CGPDFDocument {
        let provider = try #require(CGDataProvider(data: data as CFData))
        return try #require(CGPDFDocument(provider))
    }

    @Test("PDF media box matches the paper size in points, for every size", arguments: PaperSize.allCases)
    func mediaBox(paper: PaperSize) throws {
        let doc = try pages(try TargetGenerator.makePDF(spec: .mint(paperSize: paper)))
        #expect(doc.numberOfPages == 1)
        let box = try #require(doc.page(at: 1)).getBoxRect(.mediaBox)
        #expect(abs(box.width - paper.sizePoints.width) < 0.5, "\(paper) width \(box.width)")
        #expect(abs(box.height - paper.sizePoints.height) < 0.5, "\(paper) height \(box.height)")
    }

    @Test("Preview raster is the paper size at the requested PPI", arguments: [PaperSize.letter, .a4, .tabloid])
    func previewSize(paper: PaperSize) throws {
        let img = try TargetGenerator.makePreviewImage(spec: .mint(paperSize: paper), pixelsPerInch: 50)
        #expect(abs(Double(img.width) - paper.sizeInches.width * 50) <= 1)
        #expect(abs(Double(img.height) - paper.sizeInches.height * 50) <= 1)
    }

    @Test("Ladder and metric specs render to valid one-page PDFs whose QR keeps the layout")
    func ladderAndMetric() throws {
        let ladder = TargetSpec(serial: UUID().uuidString, paperSize: .letter, system: .metric,
                                ladderRows: 2, ladderCols: 3)
        let doc = try pages(try TargetGenerator.makePDF(spec: ladder))
        #expect(doc.numberOfPages == 1)
        // The QR rendered into the preview must decode to the same ladder/metric spec.
        let img = try TargetGenerator.makePreviewImage(spec: ladder, pixelsPerInch: 200)
        let decoded = try #require(ShotDetector.decodeSpec(in: img))
        #expect(decoded.serial == ladder.serial)
        #expect(decoded.ladderRows == 2 && decoded.ladderCols == 3)
        #expect(decoded.system == .metric)
    }

    @Test("Pack PDF uses each spec's own paper size and rejects mismatched token counts")
    func packMixed() throws {
        let key = Curve25519.Signing.PrivateKey()
        let specs = [TargetSpec(serial: UUID().uuidString, paperSize: .letter, origin: .vendor),
                     TargetSpec(serial: UUID().uuidString, paperSize: .tabloid, origin: .vendor)]
        let tokens = try specs.map { try TargetSerial.vendorEncode($0, privateKey: key) }
        let doc = try pages(try TargetGenerator.makePackPDF(specs: specs, tokens: tokens))
        #expect(doc.numberOfPages == 2)
        let second = try #require(doc.page(at: 2)).getBoxRect(.mediaBox)
        #expect(abs(second.width - PaperSize.tabloid.sizePoints.width) < 0.5)

        #expect(throws: (any Error).self) { try TargetGenerator.makePackPDF(specs: specs, tokens: [tokens[0]]) }
        #expect(throws: (any Error).self) { try TargetGenerator.makePackPDF(specs: [], tokens: []) }
    }

    @Test("A vendor token embedded in the preview is the token that gets read back")
    func vendorTokenInPreview() throws {
        let key = Curve25519.Signing.PrivateKey()
        let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter, origin: .vendor, vendorID: "R1")
        let token = try TargetSerial.vendorEncode(spec, privateKey: key)
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200, token: token)
        #expect(ShotDetector.readQRToken(in: img) == token)
    }

    @Test("Ladder dot grids: 2×3 and 2×5 are in reading order inside the page")
    func ladderGrids() {
        for (r, c) in [(2, 3), (2, 5)] {
            let s = TargetSpec(serial: "s", paperSize: .letter, ladderRows: r, ladderCols: c)
            let d = s.dotsInches
            #expect(d.count == r * c)
            for row in 0..<r {
                let rowDots = Array(d[(row * c)..<((row + 1) * c)])
                #expect(rowDots == rowDots.sorted { $0.x < $1.x }, "row \(row) not left→right")
                #expect(Set(rowDots.map { ($0.y * 1000).rounded() }).count == 1, "row \(row) not level")
            }
            #expect(d.allSatisfy { $0.x > 0 && $0.x < 8.5 && $0.y > 0 && $0.y < 11 })
        }
    }
}
