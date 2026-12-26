import SwiftUI

@main
struct PartyCardsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = GameModel(options: LaunchOptions())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            content
                .onChange(of: scenePhase) { _, phase in
                    model.scenePhaseChanged(
                        isActive: phase == .active, isInBackground: phase == .background)
                }
        }
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if let name = model.options.screen {
            GalleryScreen(name: name)
        } else if model.options.opensGallery {
            GalleryList()
        } else {
            RootView(model: model)
        }
        #else
        RootView(model: model)
        #endif
    }
}

struct RootView: View {
    let model: GameModel
    @Environment(\.isSceneCaptured) private var isSceneCaptured
    @State private var showsHandAnyway = false

    var body: some View {
        Group {
            if model.isShared, model.profile == nil {
                ProfileScreen(model: model, onBack: model.quit) {}
            } else if let table = model.table {
                GameScreen(model: model, table: table, hand: model.view)
            } else if model.isShared {
                LobbyScreen(model: model)
            } else {
                if let step = model.nearby.step {
                    NearbyFlow(model: model, step: step)
                } else if let step = model.gathering {
                    GatheringFlow(model: model, step: step)
                } else {
                    HomeScreen(model: model)
                }
            }
        }
        .task { await model.run() }
        .task { await model.listenForSharePlay() }
        .environment(\.seatLooks, model.looks)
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
