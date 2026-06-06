import Foundation
import Observation
import SightKit

/// Persists the user's sighting profiles (rifle / pistol / archery) and the
/// currently selected one.
@MainActor
@Observable
final class ProfileStore {
    private let defaults: UserDefaults
    private let profilesKey = "sq.profiles.v2"
    private let selectedKey = "sq.profiles.selected"

    var profiles: [Profile]
    var selectedID: UUID

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loaded: [Profile]
        if let data = defaults.data(forKey: "sq.profiles.v2"),
           let decoded = try? JSONDecoder().decode([Profile].self, from: data),
           !decoded.isEmpty {
            loaded = decoded
        } else {
            loaded = [Profile(name: "My Rifle")]
        }
        profiles = loaded
        if let raw = defaults.string(forKey: "sq.profiles.selected"), let id = UUID(uuidString: raw),
           loaded.contains(where: { $0.id == id }) {
            selectedID = id
        } else {
            selectedID = loaded[0].id
        }
    }

    var selected: Profile {
        profiles.first { $0.id == selectedID } ?? profiles[0]
    }

    func select(_ id: UUID) {
        selectedID = id
        persist()
    }

    func upsert(_ profile: Profile) {
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[i] = profile
        } else {
            profiles.append(profile)
            selectedID = profile.id
        }
        persist()
    }

    func delete(_ profile: Profile) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == profile.id }
        if selectedID == profile.id { selectedID = profiles[0].id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: profilesKey)
        }
        defaults.set(selectedID.uuidString, forKey: selectedKey)
    }
}
