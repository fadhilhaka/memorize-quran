import SwiftUI

@main
struct HifzApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(AppServices.shared.settings)
                .environmentObject(AppServices.shared.repository)
                .environmentObject(AppServices.shared.hifz)
                .environmentObject(AppServices.shared.engine)
        }
    }
}
