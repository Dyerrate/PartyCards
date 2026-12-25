import SwiftUI

@main
struct PartyCardsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = GameModel(options: LaunchOptions())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .onChange(of: scenePhase) { _, phase in
                    model.setPaused(phase != .active)
                }
        }
    }
}

struct RootView: View {
    let model: GameModel
    @Environment(\.isSceneCaptured) private var isSceneCaptured
    @State private var showsHandAnyway = false

    var body: some View {
        Group {
            if let view = model.view {
                GameScreen(model: model, view: view)
                    .task { await model.run() }
            } else {
                HomeScreen(model: model)
            }
        }
        .environment(\.captureOverride, $showsHandAnyway)
        // The choice lasts until the capture ends.
        .onChange(of: isSceneCaptured) { _, _ in showsHandAnyway = false }
        // The palette is fixed, so light and dark mode look the same.
        .environment(\.colorScheme, .light)
    }
}

/// Only the build screen has a landscape design, so everything else is locked to portrait.
final class AppDelegate: NSObject, UIApplicationDelegate {
    private static var allowed: UIInterfaceOrientationMask = .portrait

    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.allowed
    }

    static func allowLandscape(_ allow: Bool) {
        allowed = allow ? .allButUpsideDown : .portrait
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if !allow { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
        }
    }
}
