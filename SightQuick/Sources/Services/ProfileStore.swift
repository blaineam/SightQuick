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
        // Persisted in the Keychain so a delete/reinstall doesn't wipe the user's
        // sighting profiles (UserDefaults is erased on uninstall). One-time
        // migration pulls any profiles saved by older UserDefaults builds.
        var loaded: [Profile] = []
        if let data = Keychain.data(profilesKey),
           let decoded = try? JSONDecoder().decode([Profile].self, from: data) {
            loaded = decoded
        } else if let data = defaults.data(forKey: profilesKey),
                  let decoded = try? JSONDecoder().decode([Profile].self, from: data) {
            loaded = decoded // migrate from UserDefaults
        }
        if loaded.isEmpty { loaded = [Profile(name: "My Rifle")] }
        profiles = loaded

        let savedSelected = Keychain.string(selectedKey) ?? defaults.string(forKey: selectedKey)
        if let raw = savedSelected, let id = UUID(uuidString: raw),
           loaded.contains(where: { $0.id == id }) {
            selectedID = id
        } else {
            selectedID = loaded[0].id
        }
        persist() // ensure the Keychain copy exists after first run / migration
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
            Keychain.set(data, profilesKey)
            defaults.set(data, forKey: profilesKey) // mirror for debuggability
        }
        Keychain.setString(selectedID.uuidString, selectedKey)
        defaults.set(selectedID.uuidString, forKey: selectedKey)
    }
}
