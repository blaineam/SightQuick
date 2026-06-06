import Foundation
import Observation
import SightKit

/// Global, user-facing preferences. Currently just the measurement system,
/// which defaults to the device locale on first launch and can be changed in
/// Settings. Drives on-screen units and the grid/distance defaults for new
/// targets.
@MainActor
@Observable
final class AppSettings {
    private let key = "sq.units"

    var system: MeasurementSystem {
        didSet { UserDefaults.standard.set(system.rawValue, forKey: key) }
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: key)
        system = raw.flatMap(MeasurementSystem.init(rawValue:)) ?? .deviceDefault
    }
}
