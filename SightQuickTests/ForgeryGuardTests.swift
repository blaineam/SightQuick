import Foundation
import Testing
import SightKit
@testable import SightQuick

/// A controllable clock for ForgeryGuard.
@MainActor
final class Clock {
    var now: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { now = start }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

extension AppTests {
    @Suite("Forgery guard")
    @MainActor
    struct ForgeryGuardTests {
        let sb = Sandbox()
        let clock = Clock()

        private func make() -> ForgeryGuard {
            let c = clock
            return ForgeryGuard(now: { c.now })
        }

        @Test("First forgery warns only; the second locks for 1 hour")
        func escalation() {
            let g = make()
            #expect(!g.isLocked)
            #expect(g.recordForgery() == 1)
            #expect(!g.isLocked)
            #expect(g.lockoutText == "")
            #expect(g.recordForgery() == 2)
            #expect(g.isLocked)
            #expect(g.lockoutRemaining == 3_600)
            clock.advance(3_599)
            #expect(g.isLocked)
            clock.advance(2)
            #expect(!g.isLocked)
            #expect(g.lockoutRemaining == 0)
        }

        @Test("Count and lockout survive a new instance (reinstall)")
        func persists() {
            let g = make()
            g.recordForgery(); g.recordForgery(); g.recordForgery() // 3rd → 6h
            let reloaded = make()
            #expect(reloaded.forgeryCount == 3)
            #expect(reloaded.isLocked)
            #expect(abs(reloaded.lockoutRemaining - 21_600) < 1)
            // The next forgery keeps escalating from the persisted count.
            #expect(reloaded.recordForgery() == 4)
            #expect(abs(reloaded.lockoutRemaining - 86_400) < 1)
        }

        @Test("lockoutText formats days+hours, hours+minutes, and minutes")
        func lockoutText() {
            let g = make()
            g.recordForgery(); g.recordForgery()        // 1h
            #expect(g.lockoutText == "1h 0m")
            clock.advance(60 * 59 + 30)                  // 30 s left → rounds up to 1m
            #expect(g.lockoutText == "1m")
            g.recordForgery(); g.recordForgery()         // count 4 → 24h
            #expect(g.lockoutText == "1d 0h")
            clock.advance(3_600 * 2 + 60 * 15)
            #expect(g.lockoutText == "21h 45m")
            g.recordForgery()                            // 5 → 4 days
            #expect(g.lockoutText == "4d 0h")
        }

        @Test("reset clears the lockout and count, persistently")
        func reset() {
            let g = make()
            g.recordForgery(); g.recordForgery()
            g.reset()
            #expect(!g.isLocked)
            #expect(g.forgeryCount == 0)
            let reloaded = make()
            #expect(reloaded.forgeryCount == 0)
            #expect(!reloaded.isLocked)
        }

        @Test("Lockout is an absolute date: rolling the clock back keeps it locked")
        func clockRollback() {
            let g = make()
            g.recordForgery(); g.recordForgery()
            clock.advance(-86_400)
            #expect(g.isLocked)
        }

        @Test("Unlock migration runs once: clears lockout + queue, then never again")
        func unlockMigration() async {
            let g = make()
            g.recordForgery(); g.recordForgery()
            let trust = CloudKitTrust(defaults: sb.defaults, verifier: FakeVerifier(), startMonitor: false)
            trust.enqueue(serial: "stale", vendorID: "V")
            #expect(trust.pending.count == 1)

            #expect(AppEnvironment.runUnlockMigrationIfNeeded(forgeryGuard: g, cloudTrust: trust))
            #expect(!g.isLocked)
            #expect(g.forgeryCount == 0)
            #expect(trust.pending.isEmpty)

            // A later lockout must NOT be wiped by a second launch (or a reinstall,
            // since the flag lives in the Keychain).
            g.recordForgery(); g.recordForgery()
            let g2 = make()
            #expect(!AppEnvironment.runUnlockMigrationIfNeeded(forgeryGuard: g2, cloudTrust: trust))
            #expect(g2.isLocked)
            #expect(g2.forgeryCount == 2)
        }
    }
}
