//
//  SystemNowPlaying.swift
//  mediaworks
//
//  025 — WHAT IS PLAYING, ON THE LOCK SCREEN AND IN CONTROL CENTER: the title, the picture, the time, and play, pause,
//  previous, next and the scrubber. All of it is Apple's Media Player framework; this only fills it in.
//

#if os(iOS)
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class SystemNowPlaying {
    static let shared = SystemNowPlaying()

    struct Controls {
        var play: () -> Void
        var pause: () -> Void
        var next: () -> Void
        var previous: () -> Void
    }

    private var controls: Controls?
    private weak var player: AVPlayer?
    private var info: [String: Any] = [:]
    private var watches: [NSKeyValueObservation] = []
    private var jumpWatch: NSObjectProtocol?
    private var ready = false

    /// Shows what `player` has just loaded.
    func show(_ player: AVPlayer, title: String, artist: String?, picture: Data?, isSong: Bool, controls: Controls) {
        self.player = player
        self.controls = controls
        info = [MPMediaItemPropertyTitle: title,
                MPNowPlayingInfoPropertyMediaType: (isSong ? MPNowPlayingInfoMediaType.audio : .video).rawValue]
        if let artist { info[MPMediaItemPropertyArtist] = artist }
        if let image = picture.flatMap(UIImage.init(data:)) { info[MPMediaItemPropertyArtwork] = Self.artwork(image) }
        readyCommands()
        // The system runs the clock by itself; it is told again when playing, pausing, the length or the spot changes.
        watches = [player.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell() } } }]
        if let item = player.currentItem {
            watches.append(item.observe(\.duration) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell() } } })
        }
        if let jumpWatch { NotificationCenter.default.removeObserver(jumpWatch) }
        jumpWatch = NotificationCenter.default.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tell() }
        }
        tell()
    }

    /// Nothing is playing any more.
    func clear() {
        watches = []
        if let jumpWatch { NotificationCenter.default.removeObserver(jumpWatch) }
        jumpWatch = nil
        controls = nil
        player = nil
        info = [:]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // REM  Asked for off the main thread by the system, so the closure must not belong to the main actor.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func tell() {
        guard let player, !info.isEmpty else { return }
        let length = player.currentItem?.duration.seconds ?? 0, now = player.currentTime().seconds
        if length.isFinite, length > 0 { info[MPMediaItemPropertyPlaybackDuration] = length }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = now.isFinite ? now : 0
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? Double(player.rate) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func readyCommands() {
        guard !ready else { return }
        ready = true
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor (Controls) -> Void) {
            command.addTarget { _ in
                MainActor.assumeIsolated {
                    guard let controls = SystemNowPlaying.shared.controls else { return .noActionableNowPlayingItem }
                    act(controls)
                    return .success
                }
            }
        }
        on(center.playCommand) { $0.play() }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { if SystemNowPlaying.shared.player?.timeControlStatus == .paused { $0.play() } else { $0.pause() } }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { event in
            MainActor.assumeIsolated {
                guard let player = SystemNowPlaying.shared.player, let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
                player.seek(to: CMTime(seconds: event.positionTime, preferredTimescale: 600))
                return .success
            }
        }
    }
}
#endif
