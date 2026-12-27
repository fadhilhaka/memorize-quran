import CarPlay
import UIKit

/// Declared in Info.plist under CPTemplateApplicationSceneSessionRoleApplication.
/// The app only shows up in CarPlay once Apple adds the CarPlay Audio
/// entitlement to your provisioning profile.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var coordinator: CarPlayCoordinator?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        MainActor.assumeIsolated {
            let c = CarPlayCoordinator(interfaceController: interfaceController, services: AppServices.shared)
            coordinator = c
            c.start()
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        MainActor.assumeIsolated {
            coordinator = nil
        }
    }
}
