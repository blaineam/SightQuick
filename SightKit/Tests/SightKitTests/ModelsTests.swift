import Testing
import Foundation
@testable import SightKit

@Suite("Profile & model decoding")
struct ProfileDecodingTests {

    @Test("Profile decode tolerates missing fields (defaults, never throws)")
    func missingFields() throws {
        let p = try JSONDecoder().decode(Profile.self, from: Data(#"{"name":"Ruger"}"#.utf8))
        #expect(p.name == "Ruger")
        #expect(p.discipline == .rifle)
        #expect(p.clickUnit == .moa)
        #expect(p.clickValue == 0.25)
        #expect(p.distanceValue == 100)
        #expect(p.distanceUnit == .yards)
    }

    @Test("Profile decode tolerates unknown enum values and wrong types")
    func unknownValues() throws {
        let id = UUID()
        let json = #"{"id":"\#(id.uuidString)","name":"Bow","discipline":"crossbow","clickUnit":"urad","clickValue":"lots","distanceValue":20,"distanceUnit":"furlongs"}"#
        let p = try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
        #expect(p.id == id)                 // good fields survive
        #expect(p.distanceValue == 20)
        #expect(p.discipline == .rifle)     // bad ones fall back
        #expect(p.clickUnit == .moa)
        #expect(p.clickValue == 0.25)
        #expect(p.distanceUnit == .yards)
    }

    @Test("A list of profiles survives one corrupt entry without losing the others")
    func listSurvives() throws {
        let json = #"[{"name":"A","discipline":"pistol"},{},{"name":"C","distanceUnit":"meters"}]"#
        let list = try JSONDecoder().decode([Profile].self, from: Data(json.utf8))
        #expect(list.map(\.name) == ["A", "My Rifle", "C"])
        #expect(list[0].discipline == .pistol)
        #expect(list[2].distanceUnit == .meters)
    }

    @Test("Profile encode → decode round-trips every field")
    func roundTrip() throws {
        let p = Profile(name: "AR", discipline: .pistol, clickUnit: .mil, clickValue: 0.1,
                        distanceValue: 25, distanceUnit: .meters)
        let back = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        #expect(back == p)
    }

    @Test("Profile derived values: distance text, angular size, archery has no clicks")
    func derived() {
        let p = Profile(name: "x", clickUnit: .mil, clickValue: 0.1, distanceValue: 100, distanceUnit: .meters)
        #expect(p.distanceText == "100 m")
        #expect(p.angularUnitName == "MIL")
        // 1 mil at 100 m = 10 cm = 3.937 in.
        #expect(abs(p.angularSize(inches: 3.937) - 1.0) < 0.01)
        #expect(!Discipline.archery.usesClicks)
        #expect(Discipline.rifle.usesClicks && Discipline.pistol.usesClicks)
    }
}

@Suite("Measurement formatting")
struct MeasurementFormattingTests {

    @Test("Imperial lengths print inches with 2 decimals by default")
    func imperial() {
        #expect(MeasurementSystem.imperial.length(1.234) == "1.23 in")
        #expect(MeasurementSystem.imperial.length(0.5, fractionDigits: 1) == "0.5 in")
        #expect(MeasurementSystem.imperial.length(0) == "0.00 in")
    }

    @Test("Metric lengths convert inches to centimetres with 1 decimal by default")
    func metric() {
        #expect(MeasurementSystem.metric.length(1.0) == "2.5 cm")
        #expect(MeasurementSystem.metric.length(10.0) == "25.4 cm")
        #expect(MeasurementSystem.metric.length(1.0, fractionDigits: 2) == "2.54 cm")
    }

    @Test("Grid spacing: ¼ in imperial, 1 cm metric")
    func gridSpacing() {
        #expect(MeasurementSystem.imperial.gridSpacingInches == 0.25)
        #expect(abs(MeasurementSystem.metric.gridSpacingInches * 2.54 - 1.0) < 1e-9)
    }

    @Test("Archery sight-move text follows the measurement system")
    func archeryText() {
        let adj = Adjustment(kind: .sightMove, clicks: .zero, impact: Vec2(-1.0, 2.0), system: .metric)
        #expect(adj.horizontalMoveText == "2.5 cm")
        #expect(adj.moveHorizontalLabel == "Left")
        #expect(adj.moveVerticalLabel == "Up")
        #expect(adj.summary == "Move sight Left 2.5 cm, Up 5.1 cm")
    }

    @Test("Adjustment summary: zeroed, clicks with only the non-zero axis")
    func summaries() {
        #expect(Adjustment(kind: .zeroed, clicks: .zero, impact: .zero, system: .imperial).summary == "Dialed in")
        let onlyWindage = Adjustment(kind: .clicks, clicks: Vec2(-3.4, 0.2), impact: .zero, system: .imperial)
        #expect(onlyWindage.summary == "Right 3 clicks")
    }

    @Test("Paper sizes: portrait, points = 72 × inches, large-format flags")
    func paper() {
        for p in PaperSize.allCases {
            #expect(p.sizeInches.height > p.sizeInches.width, "\(p) not portrait")
            #expect(p.sizePoints.width == p.sizeInches.width * 72)
            #expect(!p.displayName.isEmpty && !p.dimensionsText.isEmpty)
        }
        #expect(PaperSize.allCases.filter(\.isLargeFormat) == [.ansiC, .archD, .a3, .a2])
        // A4 is 210 mm wide.
        #expect(abs(PaperSize.a4.sizeInches.width * 25.4 - 210) < 0.1)
    }
}

@Suite("Re-shot isolation")
struct NewShotsTests {

    @Test("newShots drops holes already recorded and keeps fresh ones")
    func isolates() {
        let known = [Shot(offsetInches: Vec2(1, 1)), Shot(offsetInches: Vec2(-2, 0))]
        let photo = [
            Shot(offsetInches: Vec2(1.05, 0.98)),   // same hole, re-detected
            Shot(offsetInches: Vec2(-2.1, 0.1)),    // same hole
            Shot(offsetInches: Vec2(0.2, 0.1)),     // new
            Shot(offsetInches: Vec2(1.5, 1.0)),     // new (0.5" from a known hole)
        ]
        let fresh = ScopeSolver.newShots(allShots: photo, known: known)
        #expect(fresh.map(\.offsetInches) == [Vec2(0.2, 0.1), Vec2(1.5, 1.0)])
    }

    @Test("newShots tolerance is configurable and strict-less-than")
    func tolerance() {
        let known = [Shot(offsetInches: Vec2(0, 0))]
        let photo = [Shot(offsetInches: Vec2(0.3, 0))]
        #expect(ScopeSolver.newShots(allShots: photo, known: known).count == 1) // 0.3 is not < 0.3
        #expect(ScopeSolver.newShots(allShots: photo, known: known, toleranceInches: 0.31).isEmpty)
        #expect(ScopeSolver.newShots(allShots: photo, known: []).count == 1)
    }

    @Test("A centred group reads as zeroed; one click off does not")
    func zeroed() {
        let profile = Profile(name: "x") // 0.25 MOA @ 100 yd ≈ 0.262 in/click
        let tight = ShotGroup(shots: [Shot(offsetInches: Vec2(0.05, -0.05)), Shot(offsetInches: Vec2(-0.05, 0.05))])
        #expect(ScopeSolver.adjustment(group: tight, profile: profile, system: .imperial).isZeroed)
        let off = ShotGroup(shots: [Shot(offsetInches: Vec2(0.3, 0)), Shot(offsetInches: Vec2(0.3, 0))])
        let adj = ScopeSolver.adjustment(group: off, profile: profile, system: .imperial)
        #expect(!adj.isZeroed)
        #expect(adj.horizontalClicks == 1)
        #expect(adj.windageLabel == "Left")
    }

    @Test("Archery calibrated adjustment re-measures the second group only")
    func archeryCalibrated() {
        let profile = Profile(name: "bow", discipline: .archery, distanceValue: 20)
        let g1 = ShotGroup(shots: [Shot(offsetInches: Vec2(5, 5))])
        let g2 = ShotGroup(shots: [Shot(offsetInches: Vec2(-1, 0.5))])
        let adj = ScopeSolver.calibratedAdjustment(firstGroup: g1, secondGroup: g2, profile: profile, system: .imperial)
        #expect(adj.kind == .sightMove)
        #expect(adj.impact == Vec2(-1, 0.5))
        #expect(adj.clicks == .zero)
    }
}
