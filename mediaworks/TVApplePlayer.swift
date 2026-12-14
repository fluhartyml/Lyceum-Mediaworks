//
//  TVApplePlayer.swift
//  mediaworks
//
//  027 — APPLE'S VIDEO PLAYER on the Apple TV. Play, pause, 10 seconds back and ahead, fast forward, rewind, subtitles and
//  audio language are all Apple's (AVPlayerViewController). Our actions are buttons in Apple's own bar.
//
// REM  HIS RULING, 2026-12-08: "apple trumps the custom code". For videos this replaces the remote layout of 2026-10-10 and
// REM  2026-10-11 (tap ◀︎ ▶︎ = 5 s, hold = previous / next, ▲ = 👍). Songs and Listen Mode keep their own screen (TVHome.swift).
// REM  STILL HIS: ▼ = 👎 + next and hold ▼ = video stats, only while Apple's bar is hidden. With the bar up, ▼ moves through it.
// REM  NO BLACK BARS: his 2026-12-08, "i like the screen flood where it gets rid of the letterboxes it makes the video
// REM  experience that much better". FillVideoView sits between Apple's picture and Apple's controls. It enlarges the whole
// REM  frame, and subtitles never showed over it (simulator, 2026-12-08), so while subtitles are on it steps aside: Apple's
// REM  picture shows whole, with its subtitles.
//

#if os(tvOS)
import SwiftUI
import AVKit

struct TVApplePlayer: UIViewControllerRepresentable {
    let theater: TVTheater
    let shuffle: Bool
    let repeatMode: RepeatMode
    /// Media File Processing adds Move to Trash.
    let offersTrash: Bool
    /// Instant Delete: Move to Trash acts on the first click.
    let trashesAtOnce: Bool
    @Binding var barShown: Bool
    let press: (RemotePress) -> Void
    let trash: () -> Void
    /// Opens the folder list (05.017). The video keeps playing until a folder is picked.
    let move: () -> Void
    /// The show's next episode, if this video is an episode with one after it (05.018).
    let nextEpisode: () -> (path: String, title: String)?
    /// Plays it from its beginning.
    let playNext: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let screen = AVPlayerViewController()
        screen.player = theater.player
        screen.delegate = context.coordinator
        context.coordinator.attach(to: screen)
        return screen
    }

    func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.fillBar(of: screen)
    }

    static func dismantleUIViewController(_ screen: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.detach()
        screen.player = nil
    }

    @MainActor
    final class Coordinator: NSObject, AVPlayerViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: TVApplePlayer
        private let fill = FillVideoView()
        private var itemWatch: NSKeyValueObservation?
        private var subtitlesWatch: NSObjectProtocol?
        private var barMade: String?
        /// The episode Apple's next-episode card is offering.
        private var proposed: String?

        init(_ parent: TVApplePlayer) { self.parent = parent }

        func attach(to screen: AVPlayerViewController) {
            let player = parent.theater.player
            if let over = screen.contentOverlayView {
                fill.player = player
                fill.translatesAutoresizingMaskIntoConstraints = false
                over.addSubview(fill)
                NSLayoutConstraint.activate([fill.leadingAnchor.constraint(equalTo: over.leadingAnchor), fill.trailingAnchor.constraint(equalTo: over.trailingAnchor),
                                             fill.topAnchor.constraint(equalTo: over.topAnchor), fill.bottomAnchor.constraint(equalTo: over.bottomAnchor)])
            }
            itemWatch = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.followSubtitles(); self?.offerNextEpisode() } }
            }
            subtitlesWatch = NotificationCenter.default.addObserver(forName: AVPlayerItem.mediaSelectionDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.followSubtitles() }
            }
            // REM  0.35 s, as before: his 2026-11-09 shakedown, a hold meant for the stats came out as 👎.
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(heldDown))
            hold.minimumPressDuration = 0.35
            let tap = UITapGestureRecognizer(target: self, action: #selector(tappedDown))
            tap.require(toFail: hold)
            for recognizer in [hold, tap] {
                recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.downArrow.rawValue)]
                recognizer.delegate = self
                screen.view.addGestureRecognizer(recognizer)
            }
        }

        func detach() {
            itemWatch = nil
            if let subtitlesWatch { NotificationCenter.default.removeObserver(subtitlesWatch) }
            subtitlesWatch = nil
            fill.player = nil
        }

        // MARK: Subtitles and the filled picture

        private func followSubtitles() {
            guard let item = parent.theater.player.currentItem else { return }
            Task {
                let group = try? await item.asset.loadMediaSelectionGroup(for: .legible)
                guard parent.theater.player.currentItem === item else { return }
                let picked = group.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0) }
                // REM  "Forced" lines are picked by the system even with subtitles Off; they must not bring the black bars back.
                let subtitlesOn = picked.map { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) } ?? false
                fill.isHidden = subtitlesOn || !NoBlackBars.isOn
            }
        }

        // MARK: The next episode

        // REM  Amber 05.018 (3) LOCKED: "yes add the next eppisode at credits". Apple's own tvOS card (AVContentProposal) offers the next
        // REM  episode when the credits begin; accepting plays it from its beginning, and the card goes away by itself if it is ignored.
        private func offerNextEpisode() {
            proposed = nil
            guard let item = parent.theater.player.currentItem, let next = parent.nextEpisode() else { return }
            Task {
                guard let length = try? await item.asset.load(.duration).seconds, length.isFinite, length > 0,
                      parent.theater.player.currentItem === item else { return }
                let begins = length - ContinueList.creditsLead(length)
                item.nextContentProposal = AVContentProposal(contentTimeForTransition: CMTime(seconds: begins, preferredTimescale: 600),
                                                             title: next.title, previewImage: nil)
                proposed = next.path
            }
        }

        func playerViewController(_ screen: AVPlayerViewController, shouldPresent proposal: AVContentProposal) -> Bool { proposed != nil }

        func playerViewController(_ screen: AVPlayerViewController, didAccept proposal: AVContentProposal) {
            if let path = proposed { parent.playNext(path) }
        }

        // MARK: Apple's bar

        func fillBar(of screen: AVPlayerViewController) {
            // Made again only when something in it changed, so the focused button is not pulled away.
            let wanted = "\(parent.shuffle) \(parent.repeatMode) \(parent.offersTrash) \(parent.trashesAtOnce)"
            guard wanted != barMade else { return }
            barMade = wanted
            func button(_ title: String, _ symbol: String, on: Bool = false, _ act: @escaping (TVApplePlayer) -> Void) -> UIAction {
                UIAction(title: title, image: UIImage(systemName: symbol), state: on ? .on : .off) { [weak self] _ in
                    if let self { act(self.parent) }
                }
            }
            var items: [UIMenuElement] = [
                // Thumbs Up first: that is where Apple's focus lands, now that ▲ opens the bar.
                button("Thumbs Up", "hand.thumbsup") { $0.press(.up) },
                button("Thumbs Down", "hand.thumbsdown") { $0.press(.down) },
                button("Previous", "backward.end") { $0.press(.holdLeft) },
                button("Next", "forward.end") { $0.press(.holdRight) },
                button(parent.shuffle ? "Shuffle On" : "Shuffle Off", parent.shuffle ? "shuffle.circle.fill" : "shuffle", on: parent.shuffle) { $0.theater.setShuffle(!$0.shuffle) },
                button(parent.repeatMode.title, parent.repeatMode == .off ? "repeat" : parent.repeatMode.symbol + ".circle.fill", on: parent.repeatMode != .off) {
                    PlayModes.shared.repeatMode = $0.repeatMode.next
                }
            ]
            // REM  Amber 05.017 LOCKED, Michael Dec 13: "move glyph as long as its obvious without much imagination". A folder glyph on Apple's bar,
            // REM  named Move to Folder (spoken), opening the same folder list as the long-press Move to Folder. Playback is not touched until a folder is picked.
            items.append(button("Move to Folder", "folder") { $0.move() })
            if parent.offersTrash {
                let trash = button("Move to Trash", "trash") { $0.trash() }
                if !parent.trashesAtOnce { trash.attributes = .destructive }
                // Without Instant Delete the button opens a menu, and the click in it is the "are you sure".
                items.append(parent.trashesAtOnce ? trash : UIMenu(title: "Move to Trash", image: UIImage(systemName: "trash"), children: [trash]))
            }
            screen.transportBarCustomMenuItems = items
        }

        func playerViewController(_ screen: AVPlayerViewController, willTransitionToVisibilityOfTransportBar visible: Bool,
                                  with coordinator: any AVPlayerViewControllerAnimationCoordinator) {
            parent.barShown = visible
        }

        // REM  A JUMP BACK IS STILL A MARK: his 2026-11-09, "i press back button to rewind at where every sound drop occurs".
        func playerViewController(_ screen: AVPlayerViewController, willResumePlaybackAfterUserNavigatedFrom old: CMTime, to new: CMTime) {
            if new < old { parent.theater.stats.mark("◀︎ pressed — your mark (sound drop?)") }
        }

        // MARK: ▼

        @objc private func tappedDown() { parent.press(.down) }
        @objc private func heldDown(_ hold: UILongPressGestureRecognizer) { if hold.state == .began { parent.press(.holdDown) } }
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool { !parent.barShown }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
#endif
