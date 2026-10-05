import Foundation
import Testing
import SightKit
@testable import SightQuick

extension AppTests {
    @Suite("Session & ladder persistence")
    @MainActor
    struct PersistenceTests {
        let sb = Sandbox()
        var sessionsURL: URL { sb.dir.appendingPathComponent("sessions.json") }
        var laddersURL: URL { sb.dir.appendingPathComponent("ladders.json") }

        private func session(_ serial: String, at t: TimeInterval, groups: [ShotGroup] = []) -> ZeroingSession {
            ZeroingSession(serial: serial, paperSize: .letter, createdAt: Date(timeIntervalSince1970: t),
                           profile: Profile(name: "R"), groups: groups)
        }

        @Test("upsert inserts, replaces by id, and keeps newest first")
        func upsertSorts() {
            let store = SessionStore(url: sessionsURL)
            let old = session("OLD", at: 1_000)
            var mid = session("MID", at: 2_000)
            let new = session("NEW", at: 3_000)
            store.upsert(mid); store.upsert(old); store.upsert(new)
            #expect(store.sessions.map(\.serial) == ["NEW", "MID", "OLD"])
            mid.groups = [ShotGroup(shots: [Shot(offsetInches: Vec2(1, 1))])]
            store.upsert(mid)
            #expect(store.sessions.count == 3)
            #expect(store.session(id: mid.id)?.groups.count == 1)
        }

        @Test("Sessions round-trip through disk, including shots and profile")
        func reload() {
            let store = SessionStore(url: sessionsURL)
            let g = ShotGroup(shots: [Shot(offsetInches: Vec2(0.5, -0.25), confidence: 0.8)])
            var s = session("S", at: 5_000, groups: [g])
            s.profile = Profile(name: "Bow", discipline: .archery, distanceValue: 20)
            s.origin = .vendor
            s.vendorID = "Ridge"
            store.upsert(s)
            let reloaded = SessionStore(url: sessionsURL)
            #expect(reloaded.sessions == [s])
        }

        @Test("delete removes from memory and disk")
        func delete() {
            let store = SessionStore(url: sessionsURL)
            let a = session("A", at: 1), b = session("B", at: 2)
            store.upsert(a); store.upsert(b)
            store.delete(a)
            #expect(SessionStore(url: sessionsURL).sessions.map(\.serial) == ["B"])
        }

        @Test("Legacy sessions without origin/vendorID decode as consumer targets")
        func legacyJSON() throws {
            let store = SessionStore(url: sessionsURL)
            let s = session("LEGACY", at: 1_700_000_000)
            store.upsert(s)
            // Strip the newer keys to mimic a file written by an older build.
            var arr = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: sessionsURL)) as? [[String: Any]])
            arr[0].removeValue(forKey: "origin")
            arr[0].removeValue(forKey: "vendorID")
            try JSONSerialization.data(withJSONObject: arr).write(to: sessionsURL)
            let reloaded = SessionStore(url: sessionsURL)
            #expect(reloaded.sessions.count == 1)
            #expect(reloaded.sessions.first?.origin == nil)
            #expect(reloaded.sessions.first?.isRangeTarget == false)
            #expect(reloaded.sessions.first?.serial == "LEGACY")
        }

        @Test("persists:false never reads or writes the file")
        func nonPersisting() throws {
            SessionStore(url: sessionsURL).upsert(session("REAL", at: 1))
            let demo = SessionStore(persists: false, url: sessionsURL)
            #expect(demo.sessions.isEmpty)
            demo.upsert(session("DEMO", at: 2))
            #expect(SessionStore(url: sessionsURL).sessions.map(\.serial) == ["REAL"])
        }

        @Test("seed replaces in memory only")
        func seed() {
            let store = SessionStore(url: sessionsURL)
            store.seed(DemoData.sessions())
            #expect(store.sessions.count == 3)
            #expect(store.sessions.first?.serial == "DEMO-0001-AAAA") // newest first
            #expect(SessionStore(url: sessionsURL).sessions.isEmpty)
        }

        @Test("An undecodable sessions file is preserved, not overwritten by the next save")
        func corruptSessionsPreserved() throws {
            let original = Data(#"[{"id":"not-a-uuid","serial":42}]"#.utf8)
            try original.write(to: sessionsURL)
            let store = SessionStore(url: sessionsURL)
            #expect(store.sessions.isEmpty)
            store.upsert(session("NEW", at: 1))
            // The user's original bytes must still exist somewhere on disk.
            let files = try FileManager.default.contentsOfDirectory(at: sb.dir, includingPropertiesForKeys: nil)
            let preserved = files.contains { (try? Data(contentsOf: $0)) == original }
            #expect(preserved, "corrupt sessions file was overwritten — data loss")
            #expect(SessionStore(url: sessionsURL).sessions.map(\.serial) == ["NEW"])
        }

        @Test("An undecodable ladders file is preserved, not overwritten by the next save")
        func corruptLaddersPreserved() throws {
            let original = Data("{ truncated".utf8)
            try original.write(to: laddersURL)
            let store = LadderStore(url: laddersURL)
            #expect(store.ladders.isEmpty)
            store.upsert(LadderDemo.session())
            let files = try FileManager.default.contentsOfDirectory(at: sb.dir, includingPropertiesForKeys: nil)
            #expect(files.contains { (try? Data(contentsOf: $0)) == original },
                    "corrupt ladders file was overwritten — data loss")
        }

        @Test("Ladders: upsert/sort/delete and disk round-trip")
        func ladders() {
            let store = LadderStore(url: laddersURL)
            let demo = LadderDemo.session()
            let newer = LadderSession(serial: "L2", paperSize: .a4, rows: 2, cols: 3,
                                      createdAt: demo.createdAt.addingTimeInterval(60),
                                      profile: Profile(name: "P"),
                                      dots: (0..<6).map { LadderDot(index: $0, label: "\($0)") })
            store.upsert(demo); store.upsert(newer)
            #expect(store.ladders.map(\.serial) == ["L2", demo.serial])
            let reloaded = LadderStore(url: laddersURL)
            #expect(reloaded.ladders == store.ladders)
            reloaded.delete(newer)
            #expect(LadderStore(url: laddersURL).ladders.map(\.serial) == [demo.serial])
            #expect(reloaded.ladder(id: demo.id)?.dots.count == 10)
        }
    }

    @Suite("Profiles")
    @MainActor
    struct ProfileStoreTests {
        let sb = Sandbox()

        @Test("First run creates a single 'My Rifle' profile and selects it")
        func firstRun() {
            let store = ProfileStore(defaults: sb.defaults)
            #expect(store.profiles.map(\.name) == ["My Rifle"])
            #expect(store.selected.id == store.profiles[0].id)
            // And it's persisted: a relaunch sees the same profile id.
            #expect(ProfileStore(defaults: sb.defaults).profiles.map(\.id) == store.profiles.map(\.id))
        }

        @Test("Migrates profiles + selection from UserDefaults into the Keychain")
        func migration() throws {
            let a = Profile(name: "A"), b = Profile(name: "B", discipline: .pistol)
            sb.defaults.set(try JSONEncoder().encode([a, b]), forKey: "sq.profiles.v2")
            sb.defaults.set(b.id.uuidString, forKey: "sq.profiles.selected")
            let store = ProfileStore(defaults: sb.defaults)
            #expect(store.profiles == [a, b])
            #expect(store.selectedID == b.id)
            // After migration the Keychain is the source of truth: wiping the
            // UserDefaults copy (as an uninstall does) loses nothing.
            let freshName = "SightQuickTests.fresh.\(UUID().uuidString)"
            let fresh = UserDefaults(suiteName: freshName)!
            defer { fresh.removePersistentDomain(forName: freshName) }
            let afterReinstall = ProfileStore(defaults: fresh)
            #expect(afterReinstall.profiles == [a, b])
            #expect(afterReinstall.selectedID == b.id)
        }

        @Test("upsert of a new profile selects it; editing keeps the selection")
        func upsert() {
            let store = ProfileStore(defaults: sb.defaults)
            let first = store.profiles[0]
            var bow = Profile(name: "Bow", discipline: .archery)
            store.upsert(bow)
            #expect(store.selectedID == bow.id)
            store.select(first.id)
            bow.name = "Compound"
            store.upsert(bow)
            #expect(store.selectedID == first.id)
            let reloaded = ProfileStore(defaults: sb.defaults)
            #expect(reloaded.profiles.map(\.name) == ["My Rifle", "Compound"])
            #expect(reloaded.selectedID == first.id)
        }

        @Test("delete never removes the last profile and reselects when the selected one goes")
        func delete() {
            let store = ProfileStore(defaults: sb.defaults)
            let only = store.profiles[0]
            store.delete(only)
            #expect(store.profiles.count == 1)
            let pistol = Profile(name: "Pistol", discipline: .pistol)
            store.upsert(pistol)           // selected
            store.delete(pistol)
            #expect(store.profiles.map(\.id) == [only.id])
            #expect(store.selectedID == only.id)
            #expect(ProfileStore(defaults: sb.defaults).selectedID == only.id)
        }

        @Test("A stale selected id falls back to the first profile")
        func staleSelection() {
            let store = ProfileStore(defaults: sb.defaults)
            store.upsert(Profile(name: "Two"))
            Keychain.setString(UUID().uuidString, "sq.profiles.selected")
            let reloaded = ProfileStore(defaults: sb.defaults)
            #expect(reloaded.selectedID == reloaded.profiles[0].id)
        }
    }

    @Suite("Settings & launch config")
    @MainActor
    struct SettingsTests {
        @Test("Measurement system defaults to the locale and persists changes")
        func measurementSystem() {
            let key = "sq.units"
            let saved = UserDefaults.standard.object(forKey: key)
            defer { UserDefaults.standard.set(saved, forKey: key) }

            UserDefaults.standard.removeObject(forKey: key)
            #expect(AppSettings().system == MeasurementSystem.deviceDefault)
            let s = AppSettings()
            s.system = .metric
            #expect(AppSettings().system == .metric)
            s.system = .imperial
            #expect(AppSettings().system == .imperial)
            UserDefaults.standard.set("klingon", forKey: key)
            #expect(AppSettings().system == MeasurementSystem.deviceDefault)
        }

        @Test("DEBUG builds honor -SQDemo; demo credits default to 12")
        func launchConfig() {
            let d = UserDefaults.standard
            let saved = (d.object(forKey: "SQDemo"), d.object(forKey: "SQDemoCredits"))
            defer { d.set(saved.0, forKey: "SQDemo"); d.set(saved.1, forKey: "SQDemoCredits") }
            d.set(false, forKey: "SQDemo")
            #expect(LaunchConfig.isDemo == ProcessInfo.processInfo.arguments.contains("-SQDemoOn"))
            d.set(true, forKey: "SQDemo")
            #if DEBUG
            #expect(LaunchConfig.isDemo)
            #else
            #expect(!LaunchConfig.isDemo) // Release must ignore injected launch args
            #endif
            d.removeObject(forKey: "SQDemoCredits")
            #expect(LaunchConfig.demoCredits == 12)
            d.set(40, forKey: "SQDemoCredits")
            #expect(LaunchConfig.demoCredits == 40)
        }

        @Test("Router push/popToRoot drive the navigation path")
        func router() {
            let r = Router()
            let id = UUID()
            r.push(.generate); r.push(.session(id))
            #expect(r.path == [.generate, .session(id)])
            r.popToRoot()
            #expect(r.path.isEmpty)
        }
    }
}
