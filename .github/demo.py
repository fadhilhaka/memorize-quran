# On the checking branch only: lets the app be started in a given state, from launch arguments.
import re
p='AyahLoop/AppDelegate.swift'; s=open(p).read()
s=s.replace("        window.makeKeyAndVisible()\n","        window.makeKeyAndVisible()\n        Demo.run(window)\n")
s+='''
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
'''
open(p,'w').write(s)
p='AyahLoop/PlayerView.swift'; s=open(p).read()
s=s.replace('@State private var sheet: Sheet?','@State private var sheet: Sheet? = Sheet(rawValue: UserDefaults.standard.string(forKey: "sheet") ?? "")'); open(p,'w').write(s)
