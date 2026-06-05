import Foundation
import Observation

/// Persists zeroing sessions as JSON in Application Support.
@MainActor
@Observable
final class SessionStore {
    private(set) var sessions: [ZeroingSession] = []
    private let url: URL
    private let persists: Bool

    init(persists: Bool = true) {
        self.persists = persists
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("sightquick-sessions.json")
        load()
    }

    func session(id: UUID) -> ZeroingSession? {
        sessions.first { $0.id == id }
    }

    func upsert(_ session: ZeroingSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[i] = session
        } else {
            sessions.append(session)
        }
        sessions.sort { $0.createdAt > $1.createdAt }
        save()
    }

    func delete(_ session: ZeroingSession) {
        sessions.removeAll { $0.id == session.id }
        save()
    }

    func load() {
        guard persists, let data = try? Data(contentsOf: url) else { return }
        if let decoded = try? JSONDecoder().decode([ZeroingSession].self, from: data) {
            sessions = decoded.sorted { $0.createdAt > $1.createdAt }
        }
    }

    func save() {
        guard persists else { return }
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Demo/screenshot seam — replaces sessions in memory without persisting.
    func seed(_ list: [ZeroingSession]) {
        sessions = list.sorted { $0.createdAt > $1.createdAt }
    }
}
