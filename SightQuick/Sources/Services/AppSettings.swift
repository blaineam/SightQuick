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
    private let defaults: UserDefaults

    var system: MeasurementSystem {
        didSet { defaults.set(system.rawValue, forKey: key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let raw = defaults.string(forKey: key)
        system = raw.flatMap(MeasurementSystem.init(rawValue:)) ?? .deviceDefault
    }
}
