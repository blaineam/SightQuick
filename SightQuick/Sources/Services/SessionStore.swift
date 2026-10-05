import Foundation
import Observation

/// Persists zeroing sessions as JSON in Application Support.
@MainActor
@Observable
final class SessionStore {
    private(set) var sessions: [ZeroingSession] = []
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
            self.url = dir.appendingPathComponent("sightquick-sessions.json")
        }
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
        } else {
            // Undecodable (corrupt, or written by a newer build): move it aside
            // so the next save() can't silently overwrite the user's history.
            StoreFile.preserveUnreadable(url)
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

/// Shared helper for the JSON-backed stores.
enum StoreFile {
    /// Renames an unreadable store file to `<name>.unreadable-<epoch>.json`
    /// (never deletes it), so it can be recovered after an app update.
    static func preserveUnreadable(_ url: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let base = url.deletingPathExtension().lastPathComponent
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("\(base).unreadable-\(stamp).\(url.pathExtension)")
        try? FileManager.default.moveItem(at: url, to: backup)
    }
}
