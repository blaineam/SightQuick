import Foundation
import Testing
import CoreGraphics
import SightKit
@testable import SightQuick

/// Pure app models — no Keychain, so these run outside the serialized suite.
@Suite("App models")
@MainActor
struct ModelTests {

    // Legacy/algo.pdf example in 0.25-MOA clicks at 100 yd.
    let profile = Profile(name: "Rifle", clickUnit: .moa, clickValue: 0.25, distanceValue: 100, distanceUnit: .yards)

    private func group(_ clicks: [(Double, Double)]) -> ShotGroup {
        let ipc = profile.inchesPerClick
        return ShotGroup(shots: clicks.map { Shot(offsetInches: Vec2($0.0 * ipc, $0.1 * ipc)) })
    }

    @Test("No groups → no adjustment and not zeroed")
    func empty() {
        let s = ZeroingSession(serial: "S", paperSize: .letter, profile: profile)
        #expect(s.currentAdjustment == nil)
        #expect(!s.isZeroed)
        #expect(!s.isCalibrated)
    }

    @Test("One group → initial adjustment (PDF: Left 16, Down 14)")
    func oneGroup() throws {
        let s = ZeroingSession(serial: "S", paperSize: .letter, profile: profile,
                               groups: [group([(16, 12), (14, 14), (18, 16)])])
        let adj = try #require(s.currentAdjustment)
        #expect(adj.horizontalClicks == 16 && adj.windageLabel == "Left")
        #expect(adj.verticalClicks == 14 && adj.elevationLabel == "Down")
        #expect(!s.isCalibrated)
    }

    @Test("Two groups → calibrated adjustment (PDF: Right 4, Down 4)")
    func twoGroups() throws {
        let s = ZeroingSession(serial: "S", paperSize: .letter, profile: profile, groups: [
            group([(16, 12), (14, 14), (18, 16)]),
            group([(-5, 3), (-6, 2), (-4, 4)]),
        ])
        let adj = try #require(s.currentAdjustment)
        #expect(s.isCalibrated)
        #expect(adj.horizontalClicks == 4 && adj.windageLabel == "Right")
        #expect(adj.verticalClicks == 4 && adj.elevationLabel == "Down")
    }

    @Test("Archery never counts as calibrated, even with two groups")
    func archery() {
        let bow = Profile(name: "Bow", discipline: .archery, distanceValue: 20)
        let g = ShotGroup(shots: [Shot(offsetInches: Vec2(1, 1))])
        let s = ZeroingSession(serial: "S", paperSize: .letter, profile: bow, groups: [g, g])
        #expect(!s.isCalibrated)
        #expect(s.currentAdjustment?.kind == .sightMove)
    }

    @Test("A centred group is zeroed")
    func zeroed() {
        let s = ZeroingSession(serial: "S", paperSize: .letter, profile: profile,
                               groups: [ShotGroup(shots: [Shot(offsetInches: Vec2(0.02, -0.03))])])
        #expect(s.isZeroed)
    }

    @Test("Default title, shortSerial, and gridless defaults")
    func defaults() {
        let s = ZeroingSession(serial: "abcdef12-3456", paperSize: .a4, profile: profile)
        #expect(s.title == "Rifle · 100 yd")
        #expect(s.shortSerial == "ABCDEF12")
        #expect(s.gridSpacingInches == 0 && s.gridLabel == "")
        #expect(!s.isRangeTarget)
        #expect(ZeroingSession(serial: "x", paperSize: .letter, profile: profile, origin: .vendor).isRangeTarget)
    }

    @Test("targetSpec reconstructs a spec whose QR token round-trips")
    func targetSpec() throws {
        let created = Date(timeIntervalSince1970: 1_750_000_000)
        let serial = UUID().uuidString
        let s = ZeroingSession(serial: serial, paperSize: .tabloid, system: .metric, createdAt: created, profile: profile)
        let spec = s.targetSpec
        #expect(spec.serial == serial)
        #expect(spec.paperSize == .tabloid)
        #expect(spec.system == .metric)
        #expect(spec.createdAt == created)
        #expect(!spec.isLadder)
        let decoded = try TargetSerial.decode(TargetSerial.encode(spec))
        #expect(decoded.serial == serial && decoded.paperSize == .tabloid && decoded.system == .metric)
    }

    @Test("ZeroingSession Codable round-trip")
    func codable() throws {
        let s = DemoData.sessions()[0]
        #expect(try JSONDecoder().decode(ZeroingSession.self, from: JSONEncoder().encode(s)) == s)
    }

    // MARK: Ladders

    @Test("chargeLabels counts up from start by step, one decimal")
    func chargeLabels() {
        #expect(LadderSession.chargeLabels(count: 5, start: 43.1, step: 0.2) == ["43.1", "43.3", "43.5", "43.7", "43.9"])
        #expect(LadderSession.chargeLabels(count: 3, start: 40, step: 0.5) == ["40.0", "40.5", "41.0"])
        #expect(LadderSession.chargeLabels(count: 0, start: 1, step: 1).isEmpty)
    }

    @Test("ranked orders fired dots by group size; bestDotIndex is the accuracy node")
    func ranked() {
        let demo = LadderDemo.session()
        // Demo sizes: [0.9, 1.3, 0.8, 1.1, 1.5, 0.5, 0.7, 1.0, 1.2, 1.4] → dot 5 is tightest.
        #expect(demo.bestDotIndex == 5)
        #expect(demo.ranked.map(\.index) == [5, 6, 2, 0, 7, 3, 8, 1, 9, 4])
        #expect(demo.shotDotCount == 10)
    }

    @Test("Unfired dots are excluded from ranking; an unfired ladder has no best dot")
    func unfired() {
        var dots = (0..<6).map { LadderDot(index: $0, label: "\($0)") }
        let ladder0 = LadderSession(serial: "L", paperSize: .letter, rows: 2, cols: 3, profile: profile, dots: dots)
        #expect(ladder0.bestDotIndex == nil)
        #expect(ladder0.shotDotCount == 0)
        dots[4].shots = [Shot(offsetInches: Vec2(0, 0)), Shot(offsetInches: Vec2(0.3, 0))]
        dots[1].shots = [Shot(offsetInches: Vec2(0, 0)), Shot(offsetInches: Vec2(1.0, 0))]
        let ladder = LadderSession(serial: "L", paperSize: .letter, rows: 2, cols: 3, profile: profile, dots: dots)
        #expect(ladder.ranked.map(\.index) == [4, 1])
        #expect(ladder.bestDotIndex == 4)
        #expect(ladder.title == "Load ladder · Rifle")
    }

    @Test("Ladder targetSpec carries rows × cols through the QR")
    func ladderSpec() throws {
        let l = LadderSession(serial: UUID().uuidString, paperSize: .letter, rows: 2, cols: 3, profile: profile,
                              dots: (0..<6).map { LadderDot(index: $0, label: "") })
        let decoded = try TargetSerial.decode(TargetSerial.encode(l.targetSpec))
        #expect(decoded.ladderRows == 2 && decoded.ladderCols == 3)
        #expect(l.targetSpec.dotsInches.count == 6)
    }

    @Test("Review hole → nearest dot assignment, within the max distance only")
    func nearestDot() {
        let dots = [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 100, y: 300)]
        #expect(LadderReviewView.nearestDot(to: CGPoint(x: 110, y: 95), dots: dots, maxDist: 50) == 0)
        #expect(LadderReviewView.nearestDot(to: CGPoint(x: 260, y: 120), dots: dots, maxDist: 50) == 1)
        #expect(LadderReviewView.nearestDot(to: CGPoint(x: 100, y: 260), dots: dots, maxDist: 50) == 2)
        #expect(LadderReviewView.nearestDot(to: CGPoint(x: 200, y: 200), dots: dots, maxDist: 50) == nil)
        #expect(LadderReviewView.nearestDot(to: .zero, dots: [], maxDist: 1_000) == nil)
    }

    // MARK: Generate pricing

    @Test("Single target costs 1; ladder costs 2")
    func cost() {
        #expect(GeneratePricing.cost(isLadder: false) == 1)
        #expect(GeneratePricing.cost(isLadder: true) == 2)
    }

    @Test("Free-target label only when the one remaining credit is the free one")
    func labels() {
        func p(_ ladder: Bool, _ balance: Int, locked: Bool = false) -> GeneratePricing {
            GeneratePricing(isLadder: ladder, balance: balance, isLocked: locked, lockoutText: "5h 2m")
        }
        #expect(p(false, 1).buttonTitle == "Generate Free Target")
        #expect(p(false, 5).buttonTitle == "Generate Target")
        #expect(p(true, 5).buttonTitle == "Generate Ladder (2 credits)")
        #expect(p(true, 1).buttonTitle == "Generate Ladder (2 credits)")
        #expect(p(false, 5, locked: true).buttonTitle == "Locked 5h 2m")
    }

    @Test("Blocked when broke, when a ladder is unaffordable, or when locked")
    func blocked() {
        func blocked(_ ladder: Bool, _ balance: Int, _ locked: Bool) -> Bool {
            GeneratePricing(isLadder: ladder, balance: balance, isLocked: locked, lockoutText: "").isBlocked
        }
        #expect(blocked(false, 0, false))
        #expect(!blocked(false, 1, false))
        #expect(blocked(true, 1, false))
        #expect(!blocked(true, 2, false))
        #expect(blocked(false, 50, true))
    }

    // MARK: Export

    @Test("pdfURL writes a one-page PDF named after the short serial")
    func pdfExport() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let url = try #require(TargetExport.pdfURL(for: spec))
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(url.lastPathComponent == "SightQuick-\(spec.shortSerial).pdf")
        let doc = try #require(CGPDFDocument(url as CFURL))
        #expect(doc.numberOfPages == 1)
        let box = try #require(doc.page(at: 1)).getBoxRect(.mediaBox)
        #expect(abs(box.width - 612) < 0.5 && abs(box.height - 792) < 0.5)
    }
}
