import SwiftUI
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        _ = RecitationPlayer.shared
        return true
    }
}

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PlayerView(player: .shared, downloads: .shared))
        self.window = window
        window.makeKeyAndVisible()
        Demo.run(window)
    }
}

@MainActor enum Demo {
    static func run(_ window: UIWindow) {
        let d = UserDefaults.standard, player = RecitationPlayer.shared
        let parts = (d.string(forKey: "choice") ?? "").split(separator: ":").compactMap { Int($0) }
        let mode: Mode = d.bool(forKey: "listen") ? .listen : .practice
        Task {
            if parts.count == 2, let surah = Surah(rawValue: parts[0]) { await player.select(Selection(surah: surah, ayah: parts[1], mode: mode), play: false) }
            let wait = d.double(forKey: "wait")
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if d.bool(forKey: "go") { await player.play() }
            let word = d.integer(forKey: "word")
            if word > 0 { await player.play(fromWord: word, in: player.selection); player.pause() }
            if d.bool(forKey: "read") { player.open() }
        }
    }
}
