import SwiftUI

struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(LadderStore.self) private var ladders
    @Environment(CloudKitTrust.self) private var cloudTrust
    @Environment(Membership.self) private var membership
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        @Bindable var cloudTrust = cloudTrust
        return NavigationStack(path: $router.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .generate: GenerateTargetView()
                    case .session(let id): SessionDetailView(sessionID: id)
                    case .ladder(let id): LadderDetailView(ladderID: id)
                    case .store: StoreView()
                    case .settings: SettingsView()
                    case .suite: StoreView(focus: StoreView.suitePlan)
                    }
                }
        }
        .modifier(PlansOfferHost())
        .fullScreenCover(item: $router.scanRequest) { request in
            ScanView(sessionID: request.sessionID)
        }
        .fullScreenCover(item: $router.activateRequest) { _ in
            ActivateView()
        }
        .fullScreenCover(item: $router.ladderScanRequest) { request in
            LadderScanView(ladderID: request.ladderID)
        }
        .task {
            handleLaunchRoute()
            await cloudTrust.reconcile()
        }
        .task { await membership.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await cloudTrust.reconcile() }
                Task { await membership.refresh() }
            }
        }
        .alert("Range Target Problem", isPresented: Binding(
            get: { cloudTrust.pendingWarning != nil },
            set: { if !$0 { cloudTrust.pendingWarning = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(cloudTrust.pendingWarning ?? "")
        }
    }

    private func handleLaunchRoute() {
        guard let route = LaunchConfig.route else { return }
        switch route {
        case "generate": router.push(.generate)
        case "store": router.push(.store)
        case "settings": router.push(.settings)
        case "activate": router.activateRequest = ActivateRequest()
        case "session":
            if let first = sessions.sessions.first { router.push(.session(first.id)) }
        case "ladder":
            if let first = ladders.ladders.first { router.push(.ladder(first.id)) }
        default: break
        }
    }
}
