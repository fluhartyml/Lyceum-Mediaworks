//
//  PlayerScreen.swift
//  mediaworks
//
//  027 — APPLE'S VIDEO PLAYER on iPhone and iPad. Play, pause, scrubbing, subtitles, audio language and AirPlay are all
//  Apple's (AVPlayerViewController), and so are their names for VoiceOver and Voice Control (line 035). Around it, a
//  standard screen: Close at the top, and our six actions in the bottom bar.
//
// REM  HIS RULING, 2026-12-08: "apple trumps the custom code". This replaces our own player of 2026-10-10 (P02–P09): the tap,
// REM  double-tap, swipe and long-press gestures, our scrubber and our control strip.
// REM  WHY THE SIX ARE OUTSIDE THE PICTURE: Apple's player takes no app buttons on iPhone and iPad (Apple TV only). Three
// REM  groups, as the HIG's Toolbars page asks, and all six must fit the smallest iPhone: he wants no "…" menu.
// REM  SIDEWAYS WITH THE PHONE LOCKED IN PORTRAIT (his P03: "i keep my iphone locked in portrait but i like watching videos in
// REM  landscape"): Apple's own full screen button now does it. A wide video turns as it fills the screen, and the app goes
// REM  back to portrait when full screen ends. The turn is Apple's requestGeometryUpdate; the phone's own lock is not touched.
//

#if os(iOS)
import SwiftUI
import AVKit

struct FullScreenPlayer: View {
    @Environment(PhonePlayer.self) private var player
    @Environment(MacLibrary.self) private var library
    private var modes: PlayModes { .shared }

    private var title: String {
        guard let path = player.current else { return "" }
        return library.snapshot?.file(at: path)?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // E-012.1: a song keeps its own screen, over a screensaver or a visualizer.
                // REM  The video stays inside the safe area: on the iPhone Duo Apple puts the bar's buttons at the side, and they
                // REM  sat on the picture (simulator, 2026-12-08).
                if player.isSong { SongScreen() } else { ApplePlayer(player: player) }
                BufferingBadge().allowsHitTesting(false)
            }
            .background(.black)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { player.fullScreen = false }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Previous", systemImage: "backward.end") { player.previous() }
                    Button("Next", systemImage: "forward.end") { player.next() }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Thumbs Up", systemImage: "hand.thumbsup") { rate(.thumbsUp) }
                    Button("Thumbs Down", systemImage: "hand.thumbsdown") { rate(.thumbsDown) }
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {
                    Toggle("Shuffle", systemImage: "shuffle", isOn: Binding { modes.shuffle } set: { player.setShuffle($0) })
                    Button(modes.repeatMode.title, systemImage: modes.repeatMode.symbol) { modes.repeatMode = modes.repeatMode.next }
                        .tint(modes.repeatMode == .off ? nil : .accentColor)
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// The rating and the uncheck go to the Mac, and the next one plays (his 2026-10-17: "uncheck and move to the next").
    private func rate(_ op: CacheRequest.Op) {
        guard let path = player.current else { return }
        library.change(op, path)
        if op == .thumbsUp { library.change(.uncheck, path) }        // 👎 unchecks by itself
        player.next()
    }
}

/// Apple's player, with its own controls.
private struct ApplePlayer: UIViewControllerRepresentable {
    let player: PhonePlayer

    func makeCoordinator() -> ScreenKeeper { player.screenKeeper }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // Coming back from the small window: the same player, so the picture flies back into it.
        if let kept = player.smallWindow { return kept }
        let screen = AVPlayerViewController()
        screen.player = player.player
        screen.delegate = context.coordinator
        // 024: leaving the app puts a playing video in Apple's small window by itself.
        screen.canStartPictureInPictureAutomaticallyFromInline = true
        screen.updatesNowPlayingInfoCenter = false          // SystemNowPlaying does it, for songs too
        context.coordinator.openFullScreenOnDuo(screen)
        return screen
    }

    func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ screen: AVPlayerViewController, coordinator: ScreenKeeper) {
        coordinator.endDuoFullScreen()
        if coordinator.player?.smallWindow !== screen { screen.player = nil }
    }
}

/// Keeps Apple's player alive while its picture is in the small window; turns a wide video sideways when Apple's full
/// screen begins, and back when it ends (iPhone only).
@MainActor
final class ScreenKeeper: NSObject, AVPlayerViewControllerDelegate {
    private(set) weak var player: PhonePlayer?
    private var turned = false

    init(_ player: PhonePlayer) { self.player = player }

    // MARK: The small window (024)

    func playerViewControllerWillStartPictureInPicture(_ screen: AVPlayerViewController) { player?.smallWindow = screen }
    func playerViewController(_ screen: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error) { player?.smallWindow = nil }
    func playerViewControllerDidStopPictureInPicture(_ screen: AVPlayerViewController) {
        player?.smallWindow = nil
        // The Duo's full screen was closed while the picture was in the small window.
        if screen === duoScreen, screen.presentingViewController == nil { duoClosed(screen) }
        // Closed with its ✕ while our screen is shut: nothing shows the picture any more.
        if player?.fullScreen == false { screen.player = nil }
    }
    func playerViewController(_ screen: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        guard let player, !player.fullScreen else { return done(true) }
        player.fullScreen = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { done(true) }      // after the screen has come up
    }

    // MARK: Full screen

    // REM  THE iPHONE DUO OPENS A VIDEO FULL SCREEN, his yes 2026-12-11: "video playback is not optomized for the iphone duo can
    // REM  you make it comply wih apples Human Interface guidelines?" The HIG asks for the full display for video; on the Duo
    // REM  Apple puts our bar's buttons at the side, so the picture shrank. Only a device with a hinge, in any pose. Once for each
    // REM  time the player opens: out of full screen, Next and the thumbs play on in place.
    // REM  Apple's player is PRESENTED over our screen, its own way to fill the display: entersFullScreenWhenPlaybackBegins only
    // REM  answers a tap on Apple's play button (Duo simulator, 2026-12-11).
    private weak var inline: AVPlayerViewController?
    private weak var duoScreen: AVPlayerViewController?

    func openFullScreenOnDuo(_ screen: AVPlayerViewController) {
        guard #available(iOS 27.1, *) else { return }
        inline = screen
        var opened = false
        screen.view.addInteraction(UIHingeInteraction { [weak self, weak screen] _, update in
            guard update.hinge != nil, !opened, let self, let screen else { return }
            opened = true
            Task { await self.present(over: screen) }
        })
    }

    private func present(over screen: AVPlayerViewController) async {
        // Our own screen finishes sliding up first.
        while screen.view.window == nil || screen.parent?.transitionCoordinator != nil || screen.viewIfLoaded?.window?.rootViewController?.transitionCoordinator != nil {
            try? await Task.sleep(for: .milliseconds(50))
            guard player?.fullScreen == true else { return }
        }
        guard player?.fullScreen == true, player?.smallWindow == nil, screen.presentedViewController == nil else { return }
        let full = AVPlayerViewController()
        full.delegate = self
        full.canStartPictureInPictureAutomaticallyFromInline = true
        full.updatesNowPlayingInfoCenter = false
        full.modalPresentationStyle = .fullScreen
        full.player = screen.player
        screen.player = nil
        duoScreen = full
        screen.present(full, animated: false)
        // The picture's shape is known once the video has loaded.
        for _ in 0..<100 where (full.player?.currentItem?.presentationSize ?? .zero) == .zero { try? await Task.sleep(for: .milliseconds(100)) }
        guard duoScreen === full, full.view.window != nil, let scene = full.view.window?.windowScene, shouldTurn(full) else { return }
        Self.turn(scene, .landscapeRight)
    }

    /// The picture goes back into our screen: the Duo's full screen was closed.
    private func duoClosed(_ full: AVPlayerViewController) {
        guard full === duoScreen, player?.smallWindow !== full else { return }
        let shared = full.player
        full.player = nil
        inline?.player = shared
        duoScreen = nil
    }

    /// Our screen is going away, or a song took over.
    func endDuoFullScreen() {
        guard let full = duoScreen, player?.smallWindow !== full else { return }
        duoScreen = nil
        full.player = nil
        full.presentingViewController?.dismiss(animated: false)
    }

    func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ screen: AVPlayerViewController) -> Bool { screen !== duoScreen }

    func playerViewController(_ screen: AVPlayerViewController, willBeginFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator) {
        guard let scene = screen.view.window?.windowScene, shouldTurn(screen) else { return }
        coordinator.animate(alongsideTransition: nil) { if !$0.isCancelled { Self.turn(scene, .landscapeRight) } }
    }

    func playerViewController(_ screen: AVPlayerViewController, willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator) {
        // REM  Apple's player pauses as full screen closes; a video that was playing carries on.
        screen.videoGravity = .resizeAspect
        let wasPlaying = screen.player?.timeControlStatus != .paused
        let scene = screen.view.window?.windowScene
        coordinator.animate(alongsideTransition: nil) {
            guard !$0.isCancelled else { return }
            if self.turned { Self.turn(scene, .portrait); self.turned = false }
            self.duoClosed(screen)
            if wasPlaying { self.player?.player.play() }
        }
    }

    /// Whether a wide video turns sideways as it fills the screen; sets Apple's fill if so.
    private func shouldTurn(_ screen: AVPlayerViewController) -> Bool {
        // REM  ONLY AN UPRIGHT, COMPACT SCREEN TURNS: an iPhone, or a closed iPhone Duo. An open Duo and an iPad are left to
        // REM  Apple's player. His 2026-12-08: "the iphones need it the apple player way because of how the apple video player
        // REM  is optomized for the DUO". Asked by Apple's size class, not the screen's shape: a shape rule (0.6) left out the
        // REM  closed Duo, where a wide video stayed small and the portrait lock gave no way to turn it.
        guard let window = screen.view.window, let size = screen.player?.currentItem?.presentationSize, size.width > size.height else { return false }
        let long = max(window.bounds.width, window.bounds.height), short = min(window.bounds.width, window.bounds.height)
        guard UIDevice.current.userInterfaceIdiom == .phone, window.traitCollection.horizontalSizeClass == .compact,
              window.bounds.width < window.bounds.height else { return false }
        turned = true
        // REM  NO BLACK BARS, with Apple's own fill setting. His 2026-12-08: "i like the screen flood where it gets rid of the
        // REM  letterboxes it makes the video experience that much better". Same limit as FillVideo.swift: no more than
        // REM  30 % may come off. Bars baked into a video stay: Apple's player can't be told where the picture is.
        if NoBlackBars.isOn {
            let shapes = (size.width / size.height) / (long / short)
            if min(shapes, 1 / shapes) >= 0.7 { screen.videoGravity = .resizeAspectFill }
        }
        return true
    }

    private static func turn(_ scene: UIWindowScene?, _ way: UIInterfaceOrientationMask) {
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: way))
    }
}

/// A song: its screensaver or visualizer, with a standard slider and play button.
private struct SongScreen: View {
    @Environment(PhonePlayer.self) private var player
    @State private var position = 0.0
    @State private var length = 1.0
    @State private var scrubbing = false

    private static func spoken(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    var body: some View {
        // Black when there is no screensaver to show.
        ZStack { Color.black; SongBackdrop(saver: player.saver) }
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Slider(value: $position, in: 0...max(length, 1)) { Text("Position") } onEditingChanged: { editing in
                        scrubbing = editing
                        if !editing { player.player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
                    }
                    // Line 035: VoiceOver says the time, not a percentage.
                    .accessibilityValue("\(Self.spoken(position)) of \(Self.spoken(length))")
                    HStack(spacing: 40) {
                        Button("Back 10 Seconds", systemImage: "10.arrow.trianglehead.counterclockwise") { player.skip(-10) }
                        Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlay() }
                            .font(.largeTitle)
                        Button("Forward 10 Seconds", systemImage: "10.arrow.trianglehead.clockwise") { player.skip(10) }
                    }
                    .font(.title)
                    .labelStyle(.iconOnly)
                }
                .padding(20)
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
                .padding(12)
            }
            .task {
                while !Task.isCancelled {
                    if !scrubbing {
                        let now = player.player.currentTime().seconds
                        position = now.isFinite ? now : 0
                        if let total = player.player.currentItem?.duration.seconds, total.isFinite, total > 0 { length = total }
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
    }
}
#endif
