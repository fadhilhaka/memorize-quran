import MediaPlayer
import UIKit
import QuranCore

/// Lock screen, Control Center, steering wheel buttons and the CarPlay
/// now-playing screen all read from MPNowPlayingInfoCenter and send
/// MPRemoteCommandCenter commands.
@MainActor
final class NowPlayingController {
    private var artworkCache: [String: MPMediaItemArtwork] = [:]

    func configureCommands(for engine: PlaybackEngine) {
        let c = MPRemoteCommandCenter.shared()

        c.playCommand.addTarget { [weak engine] _ in
            MainActor.assumeIsolated { engine?.play() }
            return .success
        }
        c.pauseCommand.addTarget { [weak engine] _ in
            MainActor.assumeIsolated { engine?.pause() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak engine] _ in
            MainActor.assumeIsolated { engine?.togglePlayPause() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak engine] _ in
            MainActor.assumeIsolated { engine?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak engine] _ in
            MainActor.assumeIsolated { engine?.previous() }
            return .success
        }
        c.changePlaybackRateCommand.supportedPlaybackRates = PlaybackEngine.rates.map { NSNumber(value: $0) }
        c.changePlaybackRateCommand.addTarget { [weak engine] event in
            guard let e = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            let newRate = e.playbackRate
            MainActor.assumeIsolated { engine?.setRate(newRate) }
            return .success
        }
        // Scrubbing would break the repeat plan, so it stays off.
        c.changePlaybackPositionCommand.isEnabled = false
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
    }

    func update(title: String, artist: String, album: String, elapsed: Double, duration: Double, rate: Double, surah: Int) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        info[MPMediaItemPropertyArtwork] = artwork(for: surah)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func artwork(for surah: Int) -> MPMediaItemArtwork {
        let phase = SkyPhase.phase(for: Date())
        let key = "\(surah)-\(phase.rawValue)"
        if let hit = artworkCache[key] { return hit }
        let made = NowPlayingController.makeArtwork(ArtworkRenderer.image(surah: surah, phase: phase))
        artworkCache[key] = made
        return made
    }

    /// Built outside the main actor on purpose: MediaPlayer calls the request
    /// handler on a background queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
