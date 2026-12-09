//
//  SystemNowPlaying.swift
//  mediaworks
//
//  025 — WHAT IS PLAYING, ON THE LOCK SCREEN AND IN CONTROL CENTER: the title, the picture, the time, and play, pause,
//  previous, next and the scrubber. iPhone, iPad and Mac (Control Center). All of it is Apple's Media Player framework; this only fills it in.
//

#if os(iOS) || os(macOS)
import AVFoundation
import MediaPlayer
#if os(iOS)
import UIKit
private typealias Picture = UIImage
#else
import AppKit
private typealias Picture = NSImage
#endif

@MainActor
final class SystemNowPlaying {
    static let shared = SystemNowPlaying()

    struct Controls {
        var play: () -> Void
        var pause: () -> Void
        /// Nil = there is nothing to go to; the button is dimmed.
        var next: (() -> Void)?
        var previous: (() -> Void)?
    }

    private var controls: Controls?
    private weak var player: AVPlayer?
    private var info: [String: Any] = [:]
    private var playerWatches: [NSKeyValueObservation] = []
    private var lengthWatch: NSKeyValueObservation?
    private var jumpWatch: NSObjectProtocol?
    private var ready = false

    /// Shows what `player` has just loaded.
    func show(_ player: AVPlayer, title: String, artist: String?, picture: Data?, isSong: Bool, controls: Controls) {
        self.player = player
        self.controls = controls
        info = [MPMediaItemPropertyTitle: title,
                MPNowPlayingInfoPropertyMediaType: (isSong ? MPNowPlayingInfoMediaType.audio : .video).rawValue]
        if let artist { info[MPMediaItemPropertyArtist] = artist }
        if let image = picture.flatMap(Picture.init(data:)) { info[MPMediaItemPropertyArtwork] = Self.artwork(image) }
        readyCommands()
        // The system runs the clock by itself; it is told again when playing, pausing, the length or the spot changes.
        // REM  The item is watched too: on the Mac a file from a server is handed to the player a moment after it was asked for.
        playerWatches = [
            player.observe(\.timeControlStatus) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell() } } },
            player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.follow() } } }
        ]
        tell()
    }

    /// Watches the item's length and jumps, and takes the artist and picture from the file when the library gave none.
    private func follow() {
        if let jumpWatch { NotificationCenter.default.removeObserver(jumpWatch) }
        jumpWatch = nil
        lengthWatch = nil
        guard let item = player?.currentItem else { return }
        lengthWatch = item.observe(\.duration) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell() } } }
        jumpWatch = NotificationCenter.default.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tell() }
        }
        tell()
        guard info[MPMediaItemPropertyArtwork] == nil || info[MPMediaItemPropertyArtist] == nil else { return }
        Task {
            guard let tags = try? await item.asset.load(.commonMetadata) else { return }
            let artist = try? await AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtist).first?.load(.stringValue)
            let picture = try? await AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtwork).first?.load(.dataValue)
            guard player?.currentItem === item, !info.isEmpty else { return }
            if info[MPMediaItemPropertyArtist] == nil, let artist { info[MPMediaItemPropertyArtist] = artist }
            if info[MPMediaItemPropertyArtwork] == nil, let image = picture.flatMap(Picture.init(data:)) { info[MPMediaItemPropertyArtwork] = Self.artwork(image) }
            tell()
        }
    }

    /// `old` is not playing anything any more. Ignored when another player has taken over since.
    func clear(_ old: AVPlayer?) {
        guard let old, old === player else { return }
        playerWatches = []
        lengthWatch = nil
        if let jumpWatch { NotificationCenter.default.removeObserver(jumpWatch) }
        jumpWatch = nil
        controls = nil
        player = nil
        info = [:]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
    }

    // REM  Asked for off the main thread by the system, so the closure must not belong to the main actor.
    private nonisolated static func artwork(_ image: Picture) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func tell() {
        guard let player, !info.isEmpty else { return }
        let length = player.currentItem?.duration.seconds ?? 0, now = player.currentTime().seconds
        if length.isFinite, length > 0 { info[MPMediaItemPropertyPlaybackDuration] = length }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = now.isFinite ? now : 0
        info[MPNowPlayingInfoPropertyPlaybackRate] = player.timeControlStatus == .playing ? Double(player.rate) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = controls?.next != nil
        center.previousTrackCommand.isEnabled = controls?.previous != nil
        #if os(macOS)
        // The Mac has no audio session to tell the system this; the app says it.
        MPNowPlayingInfoCenter.default().playbackState = player.timeControlStatus == .paused ? .paused : .playing
        #endif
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
        on(center.nextTrackCommand) { $0.next?() }
        on(center.previousTrackCommand) { $0.previous?() }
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
