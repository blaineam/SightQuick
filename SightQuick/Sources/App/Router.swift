import SwiftUI
import Observation
import SightKit

/// Stack destinations driven by `NavigationStack`.
enum Route: Hashable {
    case generate
    case session(UUID)
    case ladder(UUID)
    case store
    case settings
    case suite
}

/// Transient request to present the camera scanner for a session.
struct ScanRequest: Identifiable {
    let id = UUID()
    let sessionID: UUID
}

/// Transient request to present the "activate a vendor/range target" flow.
struct ActivateRequest: Identifiable {
    let id = UUID()
}

/// Transient request to present the multi-dot ladder scanner for a ladder.
struct LadderScanRequest: Identifiable {
    let id = UUID()
    let ladderID: UUID
}

/// Transient payload to present the review/confirm editor.
struct ReviewPayload: Identifiable {
    let id = UUID()
    let sessionID: UUID
    let result: DetectionResult
}

@MainActor
@Observable
final class Router {
    var path: [Route] = []
    var scanRequest: ScanRequest?
    var activateRequest: ActivateRequest?
    var ladderScanRequest: LadderScanRequest?
    var review: ReviewPayload?

    func push(_ route: Route) { path.append(route) }
    func popToRoot() { path.removeAll() }
}
