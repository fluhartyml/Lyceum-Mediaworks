//
//  TVHome.swift
//  mediaworks
//
//  Apple TV: the library from the Mac, on one combined Library-Theater screen.
//
// REM  HIS DESIGN, 2026-10-10 (platforms 004a–004c, LOCKED): "apple tv app has the theater tab but i dont know if it would
// REM  have library defenantly no commander" · "maybe the apple tv has a hybrid library theater apple tv exclusive app" ·
// REM  "lock the hybrid not tabed like the mac". The TV reads the Mac's cache like the iPhone; it never picks a folder.
// REM  PLAYING on the TV needs the Mac to stream the file (platforms N05) — not built yet, so this first TV build browses.
//

#if os(tvOS)
import SwiftUI
import AVKit
import MediaPlayer
import Network

/// Settings and Info, opened from the buttons at the foot of every page (TVFooter).
@MainActor
@Observable
final class TVSheets {
    var settings = false
    var info = false
}

struct TVHome: View {
    @State private var library = MacLibrary()
    @State private var theater = TVTheater()
    @State private var sheets = TVSheets()
    @Environment(\.scenePhase) private var scenePhase
    /// A title picked on the Top Shelf, waiting for the library to load (A-042), and whether Play/Pause (play) or Select
    /// (show where it is) was pressed (line 056b).
    @State private var shelfPick: (path: String, play: Bool)?
    /// Line 056b: the Library tab's pages, so Select on the Top Shelf can open the folder holding the title.
    @State private var libraryNav = LibraryNavigation()
    @State private var modules = ModuleStore.shared
    /// The tab on screen: a module's name, or Settings.
    @State private var tab = ModuleStore.shared.shown.first?.rawValue ?? TVHome.settingsTab
    private static let settingsTab = "settings"

    /// Line 056b: Play/Pause on a Top Shelf title plays it from its stop point, and what follows stays in its own group
    /// (music videos, the show's episodes, the subscription day, or its folder). Select opens where the title is, so the
    /// other episodes, music videos or subscription videos can be seen, as in Apple's TV app.
    private func openFromShelf() {
        guard let pick = shelfPick, let snapshot = library.snapshot, snapshot.file(at: pick.path) != nil else { return }
        shelfPick = nil
        let path = pick.path
        guard !pick.play else {
            // Line 056: the same queue as the Continue Watching row.
            let queue = library.playable(ContinueWatching.shared.queue(for: path, in: snapshot))
            theater.play(path, in: queue.contains(path) ? queue : [path])
            return
        }
        if theater.presented { theater.stop() }
        // A subscription video: the Subscriptions tab, with its days.
        if ContinueWatching.subscriptionDay(of: path, in: snapshot) != nil, modules.shown.contains(.subscriptions) {
            tab = AppModule.subscriptions.rawValue
            return
        }
        // A show's episode, a music video or any other video: its folder in the Library.
        guard modules.shown.contains(.library) else {
            let queue = library.playable(ContinueWatching.shared.queue(for: path, in: snapshot))
            theater.play(path, in: queue.contains(path) ? queue : [path])
            return
        }
        tab = AppModule.library.rawValue
        libraryNav.route = Self.folderRoute(ContinueWatching.folder(of: path), in: snapshot)
    }

    /// The folder's page, with each folder above it, so Back goes up one folder at a time as when browsing there
    /// (the same pages Go to Show opens). The library's top when the folder is the top or is gone.
    static func folderRoute(_ folder: String, in snapshot: LibrarySnapshot) -> [LibraryRoute] {
        var parts: [String] = []
        return folder.split(separator: "/").compactMap { part in
            parts.append(String(part))
            let path = parts.joined(separator: "/")
            return snapshot.folder(at: path) == nil ? nil : LibraryRoute.folder(path)
        }
    }

    /// Line 026: a title or playlist asked for through Siri or Shortcuts (SiriShortcuts.swift), once the library is here.
    private func openSiriPick() {
        guard let pick = SiriPick.shared.request, let snapshot = library.snapshot, snapshot.file(at: pick.path) != nil else { return }
        SiriPick.shared.request = nil
        let queue = library.playable(pick.queue.isEmpty ? snapshot.siblings(of: pick.path) : pick.queue)
        theater.play(pick.path, in: queue.contains(pick.path) ? queue : [pick.path])
    }

    var body: some View {
        VStack(spacing: 0) {
            // REM  SETTINGS and INFO — his ask, 2026-10-10: "add a settings sheet and an info sheet that has our standard
            // REM  contact / feedback and links and atteributes". INSIDE EACH PAGE since 2026-10-28, his catch: "if my focus
            // REM  goes on settings and i press the < back on my remote it backs out of the media works app where i was
            // REM  expecting it to just back to the lyceum media folders". Outside the NavigationStack, Back went to tvOS.
            if library.snapshot != nil {
                // REM  MODULES — amber 2026-12-08 line 003 (Modules.swift): Apple's tab bar across the top. Settings is the last tab
                // REM  and always there, so it is never out of reach; Back goes up to the tab bar before it leaves the app.
                TabView(selection: $tab) {
                    ForEach(modules.shown) { module in
                        Tab(tabTitle(module), systemImage: module.symbol, value: module.rawValue) { page(module) }
                    }
                    Tab("Settings", systemImage: "gearshape", value: Self.settingsTab) { TVSettingsSheet().environment(library) }
                }
                // Apple's lists on the TV put the icon right against the name; this opens a clear gap.
                .labelIconToTitleSpacing(20)
                // Line 050: the tab on screen, for a phone that follows this TV (TVPage.swift).
                .onChange(of: tab, initial: true) { TVPageNow.shared.tab = tab }
                .modifier(WatchMarksKeeper(feed: library.snapshot?.subscriptions))
            } else {
                FromYourMacView(checkNow: library.checkNow).tvFooter()
            }
        }
        .sheet(isPresented: Binding(get: { sheets.settings }, set: { sheets.settings = $0 })) {
            TVSettingsSheet().environment(theater).environment(library).modifier(RemoteQuestion(active: sheets.settings))
        }
        .sheet(isPresented: Binding(get: { sheets.info }, set: { sheets.info = $0 })) { AboutView().modifier(RemoteQuestion(active: sheets.info)) }
        // E-012.1 (2): Apple Music starting stops the TV's own player.
        .task { AppleMusicPlayback.shared.stopOthers = { [theater] in theater.stop() } }
        .environment(sheets)
        .environment(theater)
        .task { await library.keepUpToDate() }
        // E-012.1: music over video reads its tags from this listing (MusicOverVideo.swift).
        .task { ScreensaverPairing.shared.library = library }
        .task { theater.announce() }
        .onAppear { theater.isPlayable = { [library] in library.isPlayable($0) } }
        // REM  TOP SHELF (amber A-042, TopShelfFeed.swift): the shelf is rewritten whenever the stop points may have moved —
        // REM  on launch, when the player closes, and when you leave the app. A title picked on the shelf plays from its
        // REM  stop point; if the library isn't loaded yet it waits for it.
        .task { await TopShelfFeed.refresh(library.snapshot) }
        // Line 014: New Today, as videos arrive and as they are watched.
        .onChange(of: ContinueWatching.shared.paths(in: library.snapshot)) { Task { await TopShelfFeed.refresh(library.snapshot) } }
        .onChange(of: library.snapshot.flatMap { TopShelfFeed.newToday($0) }) { Task { await TopShelfFeed.refresh(library.snapshot) } }
        .onChange(of: theater.presented) { if !theater.presented { Task { await TopShelfFeed.refresh(library.snapshot) } } }
        .onChange(of: scenePhase) {
            if scenePhase != .active { Task { await TopShelfFeed.refresh(library.snapshot) } }
            if scenePhase == .background { TopShelfFeed.askForLater() }
        }
        .onChange(of: library.snapshot == nil) { openFromShelf(); openSiriPick() }
        // Line 026: Siri and Shortcuts (SiriShortcuts.swift).
        .onChange(of: SiriPick.shared.request, initial: true) { openSiriPick() }
        .onChange(of: library.snapshot?.playlists?.keys.sorted()) { MediaworksShortcuts.libraryChanged() }
        .onOpenURL { url in
            shelfPick = TopShelfFeed.path(from: url)
            openFromShelf()
        }
        .modifier(RemoteQuestion(active: !theater.presented && !sheets.settings && !sheets.info))
        .task { theater.kind = { [library] in library.snapshot?.file(at: $0) } }
        .fullScreenCover(isPresented: Binding(get: { theater.presented }, set: { theater.presented = $0 })) {
            TVPlayer().environment(theater).environment(library)
                .overlay { BufferingBadge() }
                .modifier(RemoteQuestion(active: theater.presented))
        }
    }

    /// Apple TV tabs have no badge, so the unwatched count is in the name: "Subscriptions (3)".
    private func tabTitle(_ module: AppModule) -> String {
        let count = module == .subscriptions ? PlayedMarks.shared.unwatched(library.snapshot?.subscriptions?.allPaths ?? []) : 0
        return count > 0 ? "\(module.title) (\(count.formatted()))" : module.title
    }

    @ViewBuilder private func page(_ module: AppModule) -> some View {
        switch module {
        case .library: MacLibraryView(library: library, navigation: libraryNav)
        case .subscriptions: NavigationStack { SubscriptionsList().tvFooter() }.environment(library)
        case .appleMusic: NavigationStack { AppleMusicView().pageTitle("Music") }
        }
    }
}

/// The Settings and Info buttons at the foot of a page — inside its NavigationStack page, so Back pops the page.
struct TVFooter: ViewModifier {
    @Environment(TVSheets.self) private var sheets
    @Environment(TVTheater.self) private var theater

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 40) {
                // REM  NOW PLAYING — so the TV works on its own with just the Siri Remote: back out of a video to browse, and
                // REM  this takes you straight back to it (his "make sure the apple tv works stand alone", 2026-10-10).
                // REM  HERE, NOT A ROW ABOVE THE LIST — his report 2026-12-07 (relayed by Grok): scrolling up past the list landed on
                // REM  it, and Back there left the app. Above the list it was outside the NavigationStack; down here it is inside
                // REM  the page, like Settings, so Back goes back a page and scrolling up stops at the top of the list.
                if theater.current != nil, !theater.presented {
                    Button {
                        theater.presented = true
                        theater.player.play()
                    } label: {
                        Label("Now Playing", systemImage: "play.rectangle.fill")
                    }
                    // REM  PLAYER CONTROLS ON A LONG PRESS — his ask, 2026-10-28: "long pressing on it i would like to see play
                    // REM  pause stop next previous media file". Click still goes back to the video; Stop also hides this button.
                    .accessibleContextMenu {
                        Button {
                            if theater.playing { theater.player.pause() } else { theater.player.play() }
                        } label: {
                            Label(theater.playing ? "Pause" : "Play", systemImage: theater.playing ? "pause.fill" : "play.fill")
                        }
                        Button { theater.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                        Button { theater.next() } label: { Label("Next", systemImage: "forward.end.fill") }
                        Button { theater.previous() } label: { Label("Previous", systemImage: "backward.end.fill") }
                    }
                }
                Button { sheets.settings = true } label: { Label("Settings", systemImage: "gearshape") }
                Button { sheets.info = true } label: { Label("Info", systemImage: "info.circle") }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
    }
}

/// The TV's one player — the Siri Remote and the iPhone remote (platforms 001) drive the same thing.
@MainActor
@Observable
final class TVTheater {
    let player = AVPlayer()
    /// E-012.1: the muted screensaver behind a song (MusicOverVideo.swift).
    let saver = ScreensaverPlayer()
    /// Video stats, hold ▼ (TVPlaybackStats.swift) — collected from the moment each file loads.
    let stats = PlaybackStats()
    /// The folder or playlist playing, in its play order — as listed, or shuffled.
    private(set) var order = PlayOrder()
    /// The last 👎 from the remote and when — hold ◀︎ within 10 s takes it back (2026-11-09).
    @ObservationIgnored var recentThumbDown: (path: String, at: Date)?
    private(set) var problem: String?
    var presented = false
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    /// Where each file was left (PlayPositions.swift).
    @ObservationIgnored private var keeperMade: PositionKeeper?
    private var keeper: PositionKeeper {
        if let keeperMade { return keeperMade }
        let made = PositionKeeper(player)
        keeperMade = made
        return made
    }

    var current: String? { order.current }
    var isPlaying: Bool { player.timeControlStatus != .paused }

    /// Where the video is and how long it runs, in seconds — for the time bar (N07). Kept up by a half-second watch.
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var playing = false
    @ObservationIgnored private var timeWatch: Any?

    private func watchTime() {
        guard timeWatch == nil else { return }
        timeWatch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.elapsed = time.seconds.isFinite ? time.seconds : 0
                let d = self.player.currentItem?.duration.seconds ?? 0
                self.duration = d.isFinite ? d : 0
                self.playing = self.isPlaying
            }
        }
    }

    func play(_ path: String, in queue: [String]) {
        order.start(path, in: queue, shuffle: PlayModes.shared.shuffle)
        presented = true
        load()
    }

    /// Shuffle switched in Settings while something plays: the one playing carries on, what follows changes.
    func setShuffle(_ on: Bool) {
        PlayModes.shared.shuffle = on
        order.setShuffle(on)
    }

    private func load() {
        guard let path = current else { return }
        keeper.leave()
        AppleMusicPlayback.shared.yield()
        // REM  E-012.1 — a song gets a screensaver behind it; a video plays alone.
        if let song = ScreensaverPairing.shared.song(path) { saver.start(info: song.info) } else { saver.stop() }
        Task {
            let found = await MacLibrary.playURL(path)   // E-013
            guard presented, current == path else { return }   // stopped, or another one was picked, while this one was being found (line 037)
            guard let url = found else { problem = "Your Mac is out of reach."; return }
            problem = nil
            let item = AVPlayerItem(url: url)
            item.externalMetadata = [Self.titleTag((path as NSString).deletingPathExtension.components(separatedBy: "/").last ?? path)]
            player.replaceCurrentItem(with: item)
            stats.attach(player)
            stats.watch(item, name: (path as NSString).lastPathComponent, path: path)
            elapsed = 0; duration = 0
            watchTime()
            readyMediaCommands()
            publishNowPlaying((path as NSString).deletingPathExtension.components(separatedBy: "/").last ?? path)
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
                MainActor.assumeIsolated {
                    PlaybackToggles.playedToEnd(path)   // Thumbs Up When Played 100% (PlaybackToggles.swift)
                    self.advance(ended: true)
                }
            }
            await keeper.resume(path, for: item)
            // REM  THE HEAD START — his ask 2026-11-09 after the 0:06 stall on this TV (StartBuffer.swift).
            await StartBuffer.fill(item, player: player)
            guard player.currentItem === item else { return }
            player.play()
        }
    }

    /// The name Apple's player shows over its bar.
    private static func titleTag(_ title: String) -> AVMetadataItem {
        let tag = AVMutableMetadataItem()
        tag.identifier = .commonIdentifierTitle
        tag.value = title as NSString
        tag.extendedLanguageTag = "und"
        return tag
    }

    /// Asked before moving on — a file unchecked since the queue was made (a 👎) is skipped (PL9).
    var isPlayable: (String) -> Bool = { _ in true }

    func next() { advance(ended: false) }

    /// Shuffle and Repeat decide what comes next (PlayOrder).
    private func advance(ended: Bool) {
        switch order.advance(ended: ended, modes: PlayModes.shared, isPlayable: isPlayable) {
        case .load: load()
        case .replay: startOver(playing: true)
        case .stop: stop()
        }
    }

    func previous() {
        if player.currentTime().seconds <= 3, order.back(isPlayable: isPlayable) { load() } else { startOver(playing: isPlaying) }
    }

    // REM  PAUSED WHILE IT JUMPS, as on the iPhone (PhonePlayer.startOver): jumping to the start of a playing video lost its
    // REM  first subtitle line in half the tries.
    private func startOver(playing: Bool) {
        guard !startingOver, let item = player.currentItem else { return }
        startingOver = true
        player.pause()
        Task {
            await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            startingOver = false
            if playing, player.currentItem === item { player.play() }
        }
    }
    @ObservationIgnored private var startingOver = false

    func skip(_ seconds: Double) {
        player.seek(to: CMTime(seconds: max(0, player.currentTime().seconds + seconds), preferredTimescale: 600))
    }
    // REM  STOP ALSO STOPS WHAT IS STILL LOADING (line 037): a file being found when Apple Music started was not canceled. It
    // REM  began a moment later and took the sound.
    // REM  stop() empties the order and closes the player, which is what load()'s check looks for. A counter here froze the
    // REM  picture on its first frame while the player said Playing (Apple TV simulator, 2026-12-08), cause not found.
    func stop() { keeper.leave(); player.pause(); player.replaceCurrentItem(with: nil); saver.stop(); order = PlayOrder(); presented = false }

    // MARK: Forward / reverse buttons — TV remotes over HDMI, Control Center's Apple TV Remote (platforms 004e)

    // REM  HIS ADDITION, 2026-10-10: "forgot press forward or reverse next video or previous video". Those buttons are not
    // REM  clickpad presses; they arrive as the system's media commands. Forward / skip forward = next video, reverse /
    // REM  skip back = previous; a held fast-forward / rewind (remotes that send one) scrubs. The title goes to the system
    // REM  so those remotes show what is playing.
    @ObservationIgnored private var commandsReady = false
    @ObservationIgnored private var scrubTimer: Timer?

    private func readyMediaCommands() {
        guard !commandsReady else { return }
        commandsReady = true
        let center = MPRemoteCommandCenter.shared()
        for command in [center.nextTrackCommand, center.skipForwardCommand] {
            command.isEnabled = true
            command.addTarget { _ in MainActor.assumeIsolated { self.next() }; return .success }
        }
        for command in [center.previousTrackCommand, center.skipBackwardCommand] {
            command.isEnabled = true
            command.addTarget { _ in MainActor.assumeIsolated { self.previous() }; return .success }
        }
        center.togglePlayPauseCommand.addTarget { _ in
            MainActor.assumeIsolated { if self.isPlaying { self.player.pause() } else { self.player.play() } }; return .success
        }
        center.playCommand.addTarget { _ in MainActor.assumeIsolated { self.player.play() }; return .success }
        center.pauseCommand.addTarget { _ in MainActor.assumeIsolated { self.player.pause() }; return .success }
        for (command, step) in [(center.seekForwardCommand, 10.0), (center.seekBackwardCommand, -10.0)] {
            command.addTarget { event in
                MainActor.assumeIsolated {
                    self.scrubTimer?.invalidate()
                    if (event as? MPSeekCommandEvent)?.type == .beginSeeking {
                        self.scrubTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                            MainActor.assumeIsolated { self.skip(step) }
                        }
                    }
                }
                return .success
            }
        }
    }

    /// Tells the system what is playing — the title shows on remotes and in Control Center.
    private func publishNowPlaying(_ title: String) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: title]
    }

    // MARK: The iPhone remote (platforms 001)

    /// Announces this TV on the home network for the iPhone remote; each connection is one command and one answer.
    func announce() {
        guard listener == nil, let listener = try? NWListener(using: .tcp) else { return }
        // REM  LINE 011: no name given, so the system announces its own ("Living Room"); UIDevice.name is only "Apple TV". The id is how
        // REM  a phone knows this TV again.
        let defaults = UserDefaults.standard, key = "remoteTVID"
        let id = defaults.string(forKey: key) ?? UUID().uuidString
        defaults.set(id, forKey: key)
        listener.service = NWListener.Service(type: TVRemoteService.type, txtRecord: NWTXTRecord([TVRemoteService.idKey: id]))
        listener.serviceRegistrationUpdateHandler = { change in
            MainActor.assumeIsolated { if case let .add(.service(name, _, _, _)) = change { self.networkName = name } }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            Framing.read(connection) { data in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let command = data.flatMap { try? JSONDecoder().decode(RemoteCommand.self, from: $0) }
                        // Line 011: only an allowed device controls this TV. Asking what is playing is open to all.
                        if let command, command.action != .status { RemoteAccess.shared.request(command) { self.handle(command) } }
                        let state = self.remoteState(for: command?.device)
                        let reply = (try? JSONEncoder().encode(state)) ?? Data()
                        connection.send(content: Framing.frame(reply), completion: .contentProcessed { _ in connection.cancel() })
                    }
                }
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    /// The library's entry for a path — set by TVHome, for Listen Mode.
    @ObservationIgnored var kind: (String) -> CachedFile? = { _ in nil }

    /// The name this TV is announced under.
    @ObservationIgnored private var networkName: String?

    private func remoteState(for device: String?) -> RemoteState {
        let mode = ListenMode.effective(ListenMode(rawValue: UserDefaults.standard.string(forKey: ListenMode.key) ?? "") ?? .automatic,
                                       processing: UserDefaults.standard.bool(forKey: ListenMode.processingKey))
        var state = RemoteState(tvName: networkName ?? UIDevice.current.name, path: current, isPlaying: isPlaying,
                           access: RemoteAccess.shared.state(device), elapsed: elapsed, duration: duration,
                           listening: current.map { mode.isListening(to: kind($0)) }, visualizer: saver.visualizer?.title,
                           screensaver: saver.showing, behindSong: BehindSong.current.rawValue, page: TVPageNow.shared.page)
        // TMW.003: the title and album art of what is playing, for a remote that shows them.
        if let current {
            let file = kind(current)
            state.title = file?.info?.title ?? ((current as NSString).lastPathComponent as NSString).deletingPathExtension
            state.artist = file?.info?.artist ?? file?.info?.show
            state.album = file?.info?.album
            state.artwork = file?.info?.thumbnail
            state.audio = file.map { $0.kind == "audio" }
        }
        return state
    }

    private func handle(_ command: RemoteCommand) {
        switch command.action {
        case .status, .connect: break
        case .play:
            if let shuffle = command.shuffle { setShuffle(shuffle) }
            if let path = command.path { play(path, in: command.queue ?? [path]) }
        case .behindSong: if let pick = command.value.flatMap(BehindSong.init) { UserDefaults.standard.set(pick.rawValue, forKey: BehindSong.key) }
        case .nextScreensaver: saver.showAnother()
        case .playPause: if isPlaying { player.pause() } else { player.play() }
        case .previous: previous()
        case .rewind: skip(-10)
        case .stop: stop()
        case .forward: skip(10)
        case .next: next()
        }
    }
}

/// The TV's player, driven by the Siri Remote the way he laid it out (platforms 004e).
// REM  HIS LAYOUT, 2026-10-10 13:2x: "thumbs up you press up and thumbs down press down then it skips to the next song
// REM  pressing forward once skips to the next video pressing back goes to the previous video long press forwars or back
// REM  scrubs forward or reverse." Apple's own player keeps the arrows for itself (left/right = 10 s), so this one reads
// REM  the remote's presses directly: a short press acts when it is let go; a press held past half a second acts once, the
// REM  moment the half second passes. Since N08 (2026-10-12): tap ◀︎ ▶︎ = 5 s back / ahead, hold = previous / next file.
// REM  Select / Play-Pause toggle; hold Select shows / hides the bar (N15); Back (Menu) leaves.
struct TVPlayer: View {
    @Environment(TVTheater.self) private var theater
    @Environment(MacLibrary.self) private var library
    @State private var flash: String?
    @State private var showInfo = false
    @State private var trashStep = TrashStep.none
    /// The folder list over the player (05.017).
    @State private var moving = false
    @State private var showStats = false
    @AppStorage("tvAlwaysShowFileName") private var alwaysShowFileName = false
    @AppStorage(ListenMode.processingKey) private var processing = false
    @AppStorage(ListenMode.key) private var listenMode = ListenMode.automatic
    private var listening: Bool {
        ListenMode.effective(listenMode, processing: processing).isListening(to: theater.current.flatMap { library.snapshot?.file(at: $0) })
    }
    /// Apple's bar is on the screen.
    @State private var barShown = false
    private var usesApplePlayer: Bool {
        !listening && theater.current.flatMap { library.snapshot?.file(at: $0) }?.kind != "audio"
    }
    private var podcast: Bool { theater.current.map { library.snapshot?.isPodcast($0) == true } ?? false }
    @State private var note: String?
    @State private var noteID = 0
    private var modes: PlayModes { .shared }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // 027: a video plays in Apple's player; a song, and everything in Listen Mode, keeps this app's own screen.
            if usesApplePlayer {
                TVApplePlayer(theater: theater, shuffle: modes.shuffle, repeatMode: modes.repeatMode, offersTrash: processing,
                              trashesAtOnce: library.snapshot?.deleteInstantly == true, barShown: $barShown, press: handle, trash: trashCurrent, move: { moving = theater.current != nil },
                              nextEpisode: nextEpisode, playNext: playNextEpisode)
                    .ignoresSafeArea()
                    .onDisappear { barShown = false }
            } else {
                RemotePlayerView(player: theater.player, handle: handle)
                    .ignoresSafeArea()
            }
            // E-012.1: a song's screensaver. Never focused or pressed — the remote still talks to the player under it.
            // E-014: or its visualizer.
            if theater.saver.isShowing { SongBackdrop(saver: theater.saver).ignoresSafeArea() }
            if let flash { Text(flash).font(.system(size: 220)).transition(.scale.combined(with: .opacity)) }
            if let note {
                VStack {
                    Text(note).font(.lyceumHeadline).foregroundStyle(.white)
                        .padding(.horizontal, 30).padding(.vertical, 14)
                        .background(.black.opacity(0.6), in: Capsule())
                    Spacer()
                }
                .padding(.top, 60)
                .transition(.opacity)
            }
            if ((showInfo || alwaysShowFileName) && !barShown) || theater.problem != nil { infoBar }
            if showStats { TVStatsPanel(stats: theater.stats, path: theater.current) }
        }
        // Back hides the stats first. Otherwise it is Apple's: it hides the bar, then leaves.
        .onExitCommand(perform: usesApplePlayer && showStats ? { withAnimation { showStats = false } } : nil)
        .onDisappear { if !theater.presented { theater.player.pause() } }
        .onAppear { peek(for: 5) }
        .onChange(of: theater.current) { peek(for: 5) }
        .onChange(of: showInfo) { if !showInfo { trashStep = .none } }
        .sheet(isPresented: $moving) {
            if let path = theater.current {
                MoveToFolderSheet(path: path, root: library.snapshot?.root) { folder in
                    library.send(CacheRequest(op: .moveItem, path: path, newName: folder))
                    show("📁")
                }
            }
        }
    }

    private var infoBar: some View {
        VStack {
            // 056d: on Apple's video player the file name sits at the top edge, clear of Apple's play bar and the video's lower-thirds
            // (his photo, 2026-12-24: "The Karon file name covers up the play bar"). Songs and Listen Mode keep the dark bar at the bottom.
            if !usesApplePlayer { Spacer() }
            VStack(spacing: 8) {
                if let problem = theater.problem { Text(problem) }
                // REM  THE MEDIA BUTTONS AND THE TIME BAR (platforms N07) — his words, 2026-10-11: "i like the dark bar you have
                // REM  ovrt the bottom where you have the file name showing, that area can be where the media controls can be";
                // REM  2026-10-12: "put a status bar with time and time rremaining". The buttons are the remote's keys: each lights
                // REM  when its key is pressed, and play / pause shows which the video is doing. Shown with every peek.
                if showInfo, !usesApplePlayer, theater.current != nil {
                    HStack(spacing: 70) {
                        ForEach(TVControl.allCases, id: \.self) { control in
                            Image(systemName: control == .playPause ? (theater.playing ? "pause.fill" : "play.fill") : control.symbol(podcast: listening && podcast))
                                .font(.system(size: 44))
                                .foregroundStyle(lit == control ? Color.accentColor : .white)
                                .scaleEffect(lit == control ? 1.3 : 1)
                        }
                        // Shuffle and Repeat — shown, not pressed: the bar is display only (N15); they are set in Settings.
                        Image(systemName: "shuffle")
                            .font(.system(size: 36))
                            .foregroundStyle(modes.shuffle ? Color.accentColor : .white.opacity(0.3))
                        Image(systemName: modes.repeatMode.symbol)
                            .font(.system(size: 36))
                            .foregroundStyle(modes.repeatMode == .off ? .white.opacity(0.3) : Color.accentColor)
                    }
                    .padding(.bottom, 6)
                    HStack(spacing: 24) {
                        Text(TVPlayer.clock(theater.elapsed)).monospacedDigit()
                        ProgressView(value: theater.duration > 0 ? min(theater.elapsed, theater.duration) : 0,
                                     total: max(theater.duration, 1))
                            .tint(.white)
                        Text(theater.duration > 0 ? "−" + TVPlayer.clock(theater.duration - theater.elapsed) : "−–:––").monospacedDigit()
                    }
                    .padding(.horizontal, 60)
                }
                // REM  THE FILE NAME — his ask, 2026-10-10 13:25 watching #NSYNC on the Living Room TV: "can it show the file name
                // REM  at the bottom of the screen?" Shown for 5 s when each video starts and after any press; hold center shows / hides it.
                // REM  ITS CHECKMARK BESIDE IT — his words, 2026-10-15: "i dont know how the checkmark was". Checked = in rotation.
                if let path = theater.current {
                    Label((path as NSString).lastPathComponent,
                          systemImage: library.isPlayable(path) ? "checkmark.square.fill" : "square")
                        .font(.lyceumHeadline)
                }
                if showInfo, theater.current != nil, trashStep != .none {
                    Label(trashStep == .offered ? "Move to Trash — click ●" : "Are you sure? Click ● again to move to Trash",
                          systemImage: "trash")
                        .font(.lyceumHeadline)
                        .padding(.horizontal, 24).padding(.vertical, 10)
                        .background(trashStep == .offered ? Color.white.opacity(0.25) : Color.red, in: Capsule())
                }
                // The key line only with a peek — "always" keeps just the file name on screen.
                if showInfo, !usesApplePlayer {
                    Text(listening ? "Listen Mode   " + (podcast ? "◀︎ back 15 s   ▶︎ ahead 30 s   hold ◀︎ previous   hold ▶︎ next" : "◀︎ previous song   ▶︎ next song")
                         + "   ▲ ▼ visualizer colors   hold ● bar   hold ▼ stats" :
                         ((processing ? "Processing   ▲ 👍 uncheck + next   ▼ 👎 uncheck + next" : "▲ 👍   ▼ 👎 + next")
                         + "   ◀︎ back 5 s   ▶︎ ahead 5 s   hold ◀︎ previous   hold ▶︎ next   hold ● bar" + (processing ? " + trash" : "") + "   hold ▼ stats")).foregroundStyle(.secondary)
                }
            }
            .font(.lyceumBody)
            .padding(30)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.6))
            if usesApplePlayer { Spacer() }
        }
        .foregroundStyle(.white)
        .padding(.top, usesApplePlayer ? 60 : 0)
    }

    private func handle(_ press: RemotePress) {
        // REM  MOVE TO TRASH FROM THE PLAYER — his words, 2026-10-28: "when you long press the center button the miniplayer pops
        // REM  up ... can you add a move to trash?" · "an are you sure is designed for a situation like this can it just be a
        // REM  center button again to acknowledge and agree?" Hold ● shows the bar with Move to Trash; click ● asks "Are you
        // REM  sure?"; click ● again trashes (the Mac's 30-day Lyceum Trash) and plays the next file. Any other press, or the
        // REM  bar hiding, backs out. A center click with no trash offered stays play / pause.
        // REM  Only with Media File Processing on — his words, same day: "this should be kind of toggled behind the processing
        // REM  media files toggle". Off, hold ● is just the bar, as before.
        if press == .center, showInfo, theater.current != nil, trashStep != .none {
            // REM  THE PLAYER KEEPS ITS "ARE YOU SURE?" — his own design, 2026-10-28 (above): a stray click on the remote mid-video must
            // REM  not trash what is playing. Instant Delete, which could skip it, is gone (his word 2026-12-09, menus no longer ask twice).
            if trashStep == .offered { trashStep = .asking; peek() } else { trashCurrent() }
            return
        }
        if press != .holdCenter { trashStep = .none }
        // REM  LISTEN MODE — his words, 2026-11-14: "the color changers need a way the clicker remote can work, maybe a toggle
        // REM  for listen mode and not processing mode" · "in listen mode foeward song and previous song would be needed but
        // REM  thumbs up and thumbs down probably wouldnt so uo and down to change color modes". On: tap ◀︎ ▶︎ = previous /
        // REM  next song; ▲ ▼ = the showing visualizer's next / previous color (its style list). No rating in this mode.
        // REM  Holds are unchanged (hold ◀︎ ▶︎ previous / next, hold ● bar, hold ▼ stats). Claude's calls: ▲ goes forward
        // REM  through the list, ▼ back, both wrap around; with no visualizer showing, or one with a single look, ▲ ▼ say so.
        if listening {
            switch press {
            case .up: stepColor(by: 1); return
            case .down: stepColor(by: -1); return
            // Line 010: a podcast skips 30 ahead and 15 back; one press never leaves a long episode.
            case .tapRight where podcast: theater.skip(ListenMode.ahead); light(.forward); return
            case .tapLeft where podcast: theater.skip(-ListenMode.back); light(.rewind); return
            case .tapRight: theater.next(); light(.next); return
            case .tapLeft: theater.previous(); light(.previous); return
            default: break
            }
        }
        switch press {
        // REM  MEDIA FILE PROCESSING — his design, 2026-10-15: "a 'media file processing' mode where when toggled ... when
        // REM  toggled on it uncheckes for up and down when toggled off it unchecks only when thumbs downed" · "both skip forward
        // REM  also". On: ▲ = 👍 + uncheck + next, ▼ = 👎 + next — every rated file leaves rotation, so what is left is unrated.
        // REM  Off: ▲ only rates, ▼ = 👎 + next. Replaces the Debug/TestFlight-only "▲ + next" of 2026-10-11 — a setting now,
        // REM  in every build. The 👍 goes to the Mac first, then the uncheck, in that order (one waiting list).
        case .up:
            if let path = theater.current {
                library.change(.thumbsUp, path)
                if processing { library.change(.uncheck, path) }
            }
            show("👍")
            if processing { theater.next() }
        case .down:
            if let path = theater.current {
                library.change(.thumbsDown, path)
                theater.recentThumbDown = (path, .now)
            }
            show("👎")
            theater.next()
        // REM  TAP vs HOLD (platforms N08) — his words, 2026-10-11: "fast forward is or should be right button and long press
        // REM  right button is next file and left button is rewind and previous file if long pressed" · "5" · "keep the
        // REM  iphone at 10". Replaces D004e's tap = next / previous and hold = scrub.
        case .tapRight: theater.skip(5); light(.forward)
        // REM  ◀︎ TAP IS ALSO A MARK — his idea 2026-11-09 ~12:5x: "i press back button to rewind at where every sound drop
        // REM  occurs ... so it 'tags' where the sound drops happened" → "yes add the marks". Logged at the spot BEFORE the
        // REM  jump back (just after the drop), into the stats Events and the Mac's Playback Log. The button is unchanged.
        case .tapLeft: theater.stats.mark("◀︎ pressed — your mark (sound drop?)"); theater.skip(-5); light(.rewind)
        case .holdRight: theater.next(); light(.next)
        // REM  HOLD ◀︎ WITHIN 10 s OF A 👎 TAKES IT BACK — his yes 2026-11-09 ("yes build the ▼ fix"): the 👎'd file is checked
        // REM  again, leaves Thumbs Down, and plays again. After 10 s, hold ◀︎ is the previous file as before.
        case .holdLeft:
            if let recent = theater.recentThumbDown, Date.now.timeIntervalSince(recent.at) < 10 {
                theater.recentThumbDown = nil
                library.change(.check, recent.path)
                library.send(CacheRequest(op: .removeFromPlaylist, path: recent.path, playlist: LibraryCache.thumbsDown))
                show("👎 taken back")
                theater.previous()
            } else {
                theater.previous()
            }
            light(.previous)
        case .playPause, .center: if theater.isPlaying { theater.player.pause() } else { theater.player.play() }; light(.playPause)
        // REM  HOLD CENTER SHOWS / HIDES THE BAR (platforms N15) — his words, 2026-10-13: "keep it display only and auto hide
        // REM  after 5 seconds" · "center hold shows hides the display bar". A center click stays play / pause.
        // REM  Since 2026-10-28 the bar it shows also offers Move to Trash (above).
        case .holdCenter:
            if showInfo { peekID += 1; withAnimation { showInfo = false } } else { peek(); trashStep = processing ? .offered : .none }
        // REM  HOLD ▼ = VIDEO STATS (2026-11-03, his "please add the long press down for video stats"). A tap on ▼ stays 👎 +
        // REM  next; the hold never also rates. Hold ▼ again hides them; Back hides them first, and leaves only when they're hidden.
        case .holdDown: withAnimation { showStats.toggle() }
        case .back: if showStats { withAnimation { showStats = false } } else { theater.presented = false }
        }
    }

    /// Listen Mode's ▲ ▼: the showing visualizer's next or previous color, saved like the Settings pick.
    private func stepColor(by step: Int) {
        guard theater.saver.isShowing, let kind = theater.saver.visualizer else { say("No visualizer showing"); return }
        let names = kind.modeNames
        guard names.count > 1 else { say("\(kind.title) has one look"); return }
        let now = kind.choices.mode
        let next = ((now + step) % names.count + names.count) % names.count
        UserDefaults.standard.set(next, forKey: kind.modeKey)
        say("\(kind.title): \(names[next])")
    }

    /// A short line at the top of the screen for 2 seconds.
    private func say(_ text: String) {
        noteID += 1
        let mine = noteID
        withAnimation { note = text }
        Task { try? await Task.sleep(for: .seconds(2)); if mine == noteID { withAnimation { note = nil } } }
    }

    /// Sends the playing file to the Mac's Lyceum Trash and moves on to the next one.
    /// The next episode of the show playing, for Apple's next-episode card (05.018).
    private func nextEpisode() -> (path: String, title: String)? {
        guard let path = theater.current, let snapshot = library.snapshot,
              let next = ContinueList.nextEpisode(after: path, in: snapshot), let file = snapshot.file(at: next), file.isChecked else { return nil }
        return (next, file.info?.title ?? (file.name as NSString).deletingPathExtension)
    }

    /// Accepted: the next episode plays from its beginning, and the rest of the folder follows it.
    private func playNextEpisode(_ path: String) {
        guard let snapshot = library.snapshot else { return }
        theater.play(path, in: library.playable(snapshot.siblings(of: path)))
    }

    private func trashCurrent() {
        guard let path = theater.current else { return }
        trashStep = .none
        library.send(CacheRequest(op: .trash, path: path))
        show("🗑")
        theater.next()
    }

    @State private var lit: TVControl?
    @State private var litID = 0

    /// Lights the button for the key just pressed, and peeks the bar.
    private func light(_ control: TVControl) {
        peek()
        litID += 1
        let mine = litID
        withAnimation(.easeOut(duration: 0.15)) { lit = control }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            if mine == litID { withAnimation { lit = nil } }
        }
    }

    /// 75 → "1:15", 3_725 → "1:02:05".
    static func clock(_ seconds: Double) -> String {
        let t = max(0, Int(seconds.rounded(.down)))
        let h = t / 3600, m = t / 60 % 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func show(_ symbol: String) {
        withAnimation { flash = symbol }
        Task { try? await Task.sleep(for: .seconds(0.9)); withAnimation { flash = nil } }
    }

    @State private var peekID = 0

    /// Shows the bar for 5 seconds (N15) — a newer peek restarts the clock.
    private func peek(for seconds: Double = 5) {
        peekID += 1
        let mine = peekID
        withAnimation { showInfo = true }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if mine == peekID { withAnimation { showInfo = false } }
        }
    }
}

enum RemotePress { case up, down, holdDown, tapLeft, tapRight, holdLeft, holdRight, playPause, center, holdCenter, back }

/// Move to Trash from the player's bar: offered after a center hold, then asked once more before it happens.
enum TrashStep { case none, offered, asking }

/// The media buttons in the dark bar, left to right (N07).
enum TVControl: CaseIterable {
    case previous, rewind, playPause, forward, next
    /// `podcast`: Listen Mode's 15 back and 30 ahead.
    func symbol(podcast: Bool) -> String {
        switch self {
        case .previous: "backward.end.fill"
        case .rewind: podcast ? "gobackward.15" : "gobackward.5"
        case .playPause: "play.fill"
        case .forward: podcast ? "goforward.30" : "goforward.5"
        case .next: "forward.end.fill"
        }
    }
}

/// The video, and the Siri Remote's presses — read straight from UIKit, so short and held presses can be told apart.
struct RemotePlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let handle: (RemotePress) -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.video.player = player
        controller.handle = handle
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.video.player = player
        controller.handle = handle
    }

    final class Controller: UIViewController {
        // REM  NO BLACK BARS — his "i dont want to see black bars", 11-14 (FillVideo.swift).
        let video = FillVideoView()
        var handle: (RemotePress) -> Void = { _ in }
        private var holdTimer: Timer?
        private var holdFired = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            view.addSubview(video)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            video.frame = view.bounds
        }

        // REM  The remote's presses go to the focused view and up its responder chain — so the player's own view takes focus.
        override func loadView() { view = FocusView() }
        override var preferredFocusEnvironments: [UIFocusEnvironment] { [view] }

        final class FocusView: UIView {
            override var canBecomeFocused: Bool { true }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard let type = presses.first?.type else { return super.pressesBegan(presses, with: event) }
            switch type {
            case .leftArrow, .rightArrow:
                // REM  Held past half a second = the next / previous file, once, the moment the half second passes (N08).
                let hold: RemotePress = type == .rightArrow ? .holdRight : .holdLeft
                holdFired = false
                holdTimer?.invalidate()
                holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.holdFired = true
                        self.handle(hold)
                    }
                }
            case .select:
                // REM  Center held past half a second = show / hide the bar (N15), once; a short click is play / pause.
                holdFired = false
                holdTimer?.invalidate()
                holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.holdFired = true
                        self.handle(.holdCenter)
                    }
                }
            case .downArrow:
                // REM  Down held past half a second = video stats (2026-11-03), once; a short press is 👎 + next, as before.
                // REM  SOONER: 0.35 s since 2026-11-09 — his shakedown, a hold meant for stats came out as 👎 + skip ("i was trying
                // REM  to long press down to view stats for nerds and accidentally thumbs downed"); "yes build the ▼ fix".
                holdFired = false
                holdTimer?.invalidate()
                holdTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.holdFired = true
                        self.handle(.holdDown)
                    }
                }
            case .upArrow, .playPause: break
            default: super.pressesBegan(presses, with: event)
            }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard let type = presses.first?.type else { return super.pressesEnded(presses, with: event) }
            switch type {
            case .leftArrow, .rightArrow:
                holdTimer?.invalidate(); holdTimer = nil
                if !holdFired { handle(type == .rightArrow ? .tapRight : .tapLeft) }
                holdFired = false
            case .upArrow: handle(.up)
            case .downArrow:
                holdTimer?.invalidate(); holdTimer = nil
                if !holdFired { handle(.down) }
                holdFired = false
            case .select:
                holdTimer?.invalidate(); holdTimer = nil
                if !holdFired { handle(.center) }
                holdFired = false
            case .playPause: handle(.playPause)
            case .menu: handle(.back)
            default: super.pressesEnded(presses, with: event)
            }
        }
    }
}

// MARK: - Settings

/// The TV's settings.
struct TVSettingsSheet: View {
    // REM  HIS ASK, 2026-10-10: "default show the file name for a short period of time but i want a toggle in settings to
    // REM  always show file name at the bottom of the screen". Off = the 5-second default; on = always.
    @AppStorage("tvAlwaysShowFileName") private var alwaysShowFileName = false
    @Environment(TVTheater.self) private var theater

    var body: some View {
        @Bindable var modes = PlayModes.shared
        NavigationStack {
            Form {
                TVListHeading(title: "Settings")
                // REM  MODULES — amber 2026-12-08 line 003 (Modules.swift).
                Section { NavigationLink("Modules") { ModulesSettingsView() }.accessibilityIdentifier("modules") }
                IconBadgeSection()
                RemoteDevicesSection()
                // REM  SHUFFLE and REPEAT (2026-10-14, his "play them at random shuffle repeat one or all") — set here, because
                // REM  the dark bar is display only (N15). The bar shows which are on.
                Section("Playing a folder or playlist") {
                    Toggle("Shuffle", isOn: Binding(get: { modes.shuffle }, set: { theater.setShuffle($0) }))
                    InfoButton("Plays the folder or playlist in random order.")
                    SettingPicker("Repeat", shown: modes.repeatMode.title, selection: $modes.repeatMode) {
                        ForEach(RepeatMode.allCases) { Text($0.title).tag($0) }
                    }
                    InfoButton("Repeat One plays the same video again when it ends; Next still moves on. Repeat All starts the folder or playlist over.")
                }
                Section("While a video plays") {
                    NoBlackBarsToggle()
                    Toggle("Always show the file name", isOn: $alwaysShowFileName)
                    InfoButton("Always show the file name on — it stays at the bottom of the screen the whole time.\n\nOff — it shows for 5 seconds when each video starts, and after a remote press.")
                }
                MacPickerSection()
                // REM  ADVANCED — his words 2026-12-09: "settings could have a 'power users' section where all the options like music
                // REM  video processing listen mode perminantly delete" · "advanced is mac power users is PC :)". The everyday
                // REM  choices stay here; the rest is one press away. Last, before the build line.
                Section { NavigationLink("Advanced") { TVAdvancedSettings().environment(theater) }.accessibilityIdentifier("advanced") }
                Section { Text("Build \(BuildStamp.number) · \(BuildStamp.commit)").foregroundStyle(.secondary) }
            }
            .pageTitle("Settings")
        }
    }
}

/// Settings → Advanced on the Apple TV: the power-user choices (his 2026-12-09 "power users" section).
struct TVAdvancedSettings: View {
    @AppStorage(ListenMode.processingKey) private var processing = false
    @AppStorage(ListenMode.key) private var listenMode = ListenMode.automatic
    var body: some View {
        Form {
            TVListHeading(title: "Advanced")
            Section("Navigation") { AdvancedNavigationToggle() }
            // REM  MEDIA FILE PROCESSING ABOVE LISTEN MODE — his yes, 2026-12-22: the switch that controls comes first, and while it
            // REM  is on Listen Mode shows Off and is dimmed (Apple's .disabled), without changing the saved Listen Mode choice.
            // REM  THE WORDS ARE ON SCREEN HERE, NOT UNDER AN (i) — his ask 2026-12-07 (relayed by Grok). A Toggle's second Text is
            // REM  Apple's subtitle; a footer can't take focus on the TV (simulator, 2026-12-07). The words describe Apple's video
            // REM  player (027), where Move to Trash is on the player bar.
            Section("Rating with the remote") {
                Toggle(isOn: $processing) {
                    Text("Media File Processing")
                    Text("""
                        On: 👍 and 👎 both uncheck the file and play the next one, and Move to Trash is on Apple's video player bar. Listen Mode is off while this is on.
                        Off: only 👎 unchecks and plays the next one.
                        Thumbs Down creates a playlist, the same as Thumbs Up.
                        """)
                        .font(.body)
                        .foregroundStyle(Color.primary)   // .secondary faded the tint to near white on the focused row
                }
            }
            // REM  LISTEN MODE (his 11-14) — see TVPlayer.handle.
            Section("Listen Mode") {
                SettingPicker("Listen Mode", shown: processing ? ListenMode.off.title : listenMode.title, selection: $listenMode) {
                    ForEach(ListenMode.allCases) { Text($0.title).tag($0) }
                }
                .disabled(processing)
                InfoButton("Automatic — Listen Mode comes on when a song or an audio podcast plays, and goes off when a video plays. Music videos are videos.\n\nIn Listen Mode, ◀︎ and ▶︎ go to the previous and next song, and ▲ and ▼ change the visualizer's colors. For a podcast, ◀︎ goes back 15 seconds and ▶︎ ahead 30; hold them to change episodes. The remote doesn't rate songs in this mode.\n\nOn — Listen Mode for everything.\n\nOff — the remote always works as set above: ▲ 👍, ▼ 👎, ◀︎ and ▶︎ 5 seconds back and ahead.\n\nWhile Media File Processing is on, Listen Mode is off.")
            }
            // REM  BUFFER BEFORE PLAYING — his word 2026-11-09 (StartBuffer.swift).
            Section("Buffer before playing") { StartBufferPicker() }
            // REM  UNCHECK AFTER PLAYING / THUMBS UP WHEN PLAYED 100% — his "lets add those toggles", Dec 24, 2026 (PlaybackToggles.swift).
            Section("After playing") { PlaybackToggleRows() }
            // REM  RESET PLAYBACK POSITIONS — his yes 2026-11-16 (PlayPositions.resetAll).
            Section("Where you stopped") {
                ResetPositionsButton()
                InfoButton("Every video and song forgets where you stopped and starts from the beginning next time — on this Apple TV and, through iCloud, on your other devices. A file you play afterward remembers its new spot as usual.")
            }
            // REM  E-012.1 — the same tags and pairings as the Mac's Settings tab, kept on the Mac.
            Section { NavigationLink("Music Over Video") { MusicOverVideoSettings().pageTitle("Music Over Video") } }
            // REM  LOCAL NETWORK — amber 001.13 / 002.2, 2026-11-07 (MacFinder.swift).
            LocalNetworkSection()
            // REM  RESTART SERVER — line 044 (RestartServer.swift).
            RestartServerSection()
        }
        .pageTitle("Advanced")
    }
}

// MARK: - Light upkeep on the TV (platforms 004c)

/// A pick list for Genre and Media Kind, a title fix, and Thumbs Up on or off — each sent to the Mac.
// REM  HIS WORDS, 2026-10-10: "i dont think the apple tv would neccesarily write to the library, no meta tags, maybe an
// REM  ocasional edit or spell correction but not a primary driver. just mantenance and upkeep. moving from one playlist to
// REM  another" · "maybe a field like genre or media type is a drop down where the user changes the selection type and
// REM  doesnt have to type anything." Nothing here is typed except the title fix.
struct TVEditSheet: View {
    let path: String
    let file: CachedFile
    @Environment(MacLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""

    /// Media Kind codes as the MP4 tag stores them.
    private static let kinds: [(name: String, code: String)] = [("Music", "1"), ("Music Video", "6"), ("Movie", "9"), ("TV Show", "10")]

    private var genres: [String] {
        var all = Set<String>()
        func walk(_ folder: CachedFolder) {
            folder.files.compactMap(\.info?.genre).forEach { all.insert($0) }
            folder.folders.forEach(walk)
        }
        if let root = library.snapshot?.root { walk(root) }
        return all.sorted()
    }

    private var thumbedUp: Bool { library.snapshot?.isThumbedUp(path) ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section("005 Genre — now: \(file.info?.genre ?? "none")") {
                    SettingPicker("Genre", shown: file.info?.genre ?? "None", selection: Binding(get: { file.info?.genre ?? "" }, set: { send(["genre": $0]) })) {
                        ForEach(genres, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section("024 Media Kind — now: \(file.info?.mediaKind ?? "none")") {
                    SettingPicker("Media Kind", shown: file.info?.mediaKind ?? "None", selection: Binding(get: { Self.kinds.first { $0.name == file.info?.mediaKind }?.code ?? "" },
                                                            set: { send(["mediaKind": $0]) })) {
                        ForEach(Self.kinds, id: \.code) { Text($0.name).tag($0.code) }
                    }
                }
                Section("001 Title — spelling fix") {
                    TextField("Title", text: $title)
                    Button("Send the Corrected Title") { send(["title": title]) }
                        .disabled(title.isEmpty || title == file.info?.title)
                }
                // REM  MOVING BETWEEN PLAYLISTS (004c, N06) — "moving from one playlist to another": every playlist is a row,
                // REM  ✓ when this file is in it; select a row to put the file in or take it out. Out of one + into another = a move.
                Section("Playlists — select to add or take out") {
                    Button(thumbedUp ? "✓  Thumbs Up — take out" : "\(library.snapshot?.thumbsUpList(for: path) ?? "Thumbs Up") — add") {
                        library.change(thumbedUp ? .unthumb : .thumbsUp, path)
                    }
                    ForEach(library.playlistNames.filter { !LibraryCache.isThumbsUp($0) && !LibraryCache.isWatchlist($0) }, id: \.self) { name in
                        let isIn = library.snapshot?.playlists?[name]?.contains(path) ?? false
                        Button(isIn ? "✓  \(name) — take out" : "\(name) — add") {
                            library.send(CacheRequest(op: isIn ? .removeFromPlaylist : .addToPlaylist, path: path, playlist: name))
                        }
                    }
                }
            }
            .navigationTitle(file.info?.title ?? file.name)
        }
        .onAppear { title = file.info?.title ?? "" }
    }

    private func send(_ tags: [String: String]) {
        library.send(CacheRequest(op: .setTags, path: path, tags: tags))
    }
}
#endif
