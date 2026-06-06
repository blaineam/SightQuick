import SwiftUI

struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .generate: GenerateTargetView()
                    case .session(let id): SessionDetailView(sessionID: id)
                    case .store: StoreView()
                    case .settings: SettingsView()
                    }
                }
        }
        .fullScreenCover(item: $router.scanRequest) { request in
            ScanView(sessionID: request.sessionID)
        }
        .fullScreenCover(item: $router.activateRequest) { _ in
            ActivateView()
        }
        .task { handleLaunchRoute() }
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
        default: break
        }
    }
}
