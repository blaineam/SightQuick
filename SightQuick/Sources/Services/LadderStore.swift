import Foundation
import Observation

/// Persists load-development ladder sessions as JSON in Application Support.
@MainActor
@Observable
final class LadderStore {
    private(set) var ladders: [LadderSession] = []
    private let url: URL
    private let persists: Bool

    /// `url` overrides the backing file (tests use a temp dir). Default: App Support.
    init(persists: Bool = true, url: URL? = nil) {
        self.persists = persists
        if let url {
            self.url = url
        } else {
            let dir = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("sightquick-ladders.json")
        }
        load()
    }

    func ladder(id: UUID) -> LadderSession? { ladders.first { $0.id == id } }

    func upsert(_ ladder: LadderSession) {
        if let i = ladders.firstIndex(where: { $0.id == ladder.id }) {
            ladders[i] = ladder
        } else {
            ladders.append(ladder)
        }
        ladders.sort { $0.createdAt > $1.createdAt }
        save()
    }

    func delete(_ ladder: LadderSession) {
        ladders.removeAll { $0.id == ladder.id }
        save()
    }

    func load() {
        guard persists, let data = try? Data(contentsOf: url) else { return }
        guard let decoded = try? JSONDecoder().decode([LadderSession].self, from: data) else {
            // See SessionStore.load(): never let the next save() overwrite it.
            StoreFile.preserveUnreadable(url)
            return
        }
        ladders = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    func save() {
        guard persists, let data = try? JSONEncoder().encode(ladders) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func seed(_ list: [LadderSession]) { ladders = list.sorted { $0.createdAt > $1.createdAt } }
}
