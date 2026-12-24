//
//  PhonePlayer.swift
//  mediaworks
//
//  iPhone and iPad: Library and Theater as two swipeable pages, and the full-screen player for this device's copies.
//
// REM  HIS DESIGN, 2026-10-10 (platforms P01–P09) was our own full-screen player with its own gestures. Since line 027
// REM  (2026-12-08, "apple trumps the custom code") the player is Apple's: PlayerScreen.swift.
//

#if os(iOS)
import SwiftUI
import AVKit
import UniformTypeIdentifiers

/// What is playing on this device, and the files Next and Previous step through.
@MainActor
@Observable
final class PhonePlayer {
    /// The folder or playlist playing (library-relative paths), in its play order — as listed, or shuffled.
    private(set) var order = PlayOrder()
    var fullScreen = false
    /// Which module shows (Modules.swift).
    var module = ModuleStore.shared.shown.first ?? .library
    /// The Settings sheet, opened by the gear on every module.
    var showingSettings = false
    let player = AVPlayer()
    /// Apple's player while its picture is in the small window, so closing our screen does not end it (024, PlayerScreen.swift).
    @ObservationIgnored var smallWindow: AVPlayerViewController?
    @ObservationIgnored private(set) lazy var screenKeeper = ScreenKeeper(self)
    /// The library's entry for a path, set by PhoneHome: the Lock Screen's title and picture (025).
    @ObservationIgnored var entry: (String) -> CachedFile? = { _ in nil }
    /// E-012.1: the muted screensaver behind a song (MusicOverVideo.swift).
    let saver = ScreensaverPlayer()
    /// The same stats watch as the TV's, without a panel — its events go to the Mac's Playback Log (PlaybackLog.swift).
    @ObservationIgnored let stats = PlaybackStats()
    private(set) var isPlaying = false
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    // REM  027: Apple's controls (and AirPlay, and a phone call) pause the player themselves, so `isPlaying` follows the player.
    // REM  Not while a video is getting its head start: the player is paused then, but it is on its way.
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var statusWatch: NSKeyValueObservation?

    init() {
        LocalRemoteHost.shared.register(self)   // TMW.005: remotes can drive this player (LocalRemote.swift)
        statusWatch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isStarting else { return }
                self.isPlaying = self.player.timeControlStatus != .paused
            }
        }
    }
    /// Where each file was left (PlayPositions.swift).
    @ObservationIgnored private var keeperMade: PositionKeeper?
    private var keeper: PositionKeeper {
        if let keeperMade { return keeperMade }
        let made = PositionKeeper(player)
        keeperMade = made
        return made
    }

    var current: String? { order.current }

    /// A song, by the Mac's listing or by its own name.
    // REM  Only This Device has no listing from the Mac, so a song there was taken for a video and Apple's player showed its
    // REM  QuickTime logo (simulator, 2026-12-08). It gets its own screen and a visualizer like any other song.
    private(set) var isSong = false

    /// Why the last Play did not start — shown on the Theater page.
    private(set) var problem: String?

    /// Play On (line 011): hands a play to the picked Apple TV. False = this device plays it.
    @ObservationIgnored var playElsewhere: (String, [String]) -> Bool = { _, _ in false }

    /// Plays `path`, with `queue` (the files around it) for Next and Previous.
    func play(_ path: String, in queue: [String]) {
        if playElsewhere(path, queue) {
            if fullScreen || isPlaying { stop() }
            if ModuleStore.shared.isOn(.theater) { module = .theater }
            return
        }
        order.start(path, in: queue, shuffle: PlayModes.shared.shuffle)
        load()
        if ModuleStore.shared.isOn(.theater) { module = .theater }
        fullScreen = true
    }

    /// Shuffle switched while playing: the one playing carries on, what follows changes.
    func setShuffle(_ on: Bool) {
        PlayModes.shared.shuffle = on
        order.setShuffle(on)
    }

    // REM  THIS DEVICE'S COPY FIRST, OTHERWISE STREAMED FROM THE MAC (platforms 002c, N05).
    private func load() {
        guard let path = current else { return }
        loading += 1
        let mine = loading
        keeper.leave()
        AppleMusicPlayback.shared.yield()
        // REM  E-012.1 — a song gets a screensaver behind it; a video plays alone.
        let song = ScreensaverPairing.shared.song(path)
        isSong = song != nil || UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .audio) == true
        if isSong { saver.start(info: song?.info) } else { saver.stop() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        // REM  YOUR OWN VIDEOS (amber 004.1, his 2026-11-09 "videos i put on my self should play") play from My Videos.
        let local = MyVideos.url(forPlayerPath: path) ?? DeviceSync.localURL(path)
        if FileManager.default.fileExists(atPath: local.path) {
            start(local, path)
        } else {
            Task {
                let found = await MacLibrary.playURL(path)   // E-013
                guard mine == loading else { return }        // stopped, or another one was picked (line 037, as on the Apple TV)
                if let url = found { start(url, path) }
                else { problem = "Your Mac is out of reach, and this file has no copy on this device."; stop() }
            }
        }
    }

    /// Plays `url` — this device's copy or the Mac's stream — from where `path` was left.
    private func start(_ url: URL, _ path: String) {
        problem = nil
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        stats.attach(player)
        stats.watch(item, name: (path as NSString).lastPathComponent, path: path)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
            MainActor.assumeIsolated {
                PlaybackToggles.playedToEnd(path)   // Thumbs Up When Played 100% (PlaybackToggles.swift)
                self.advance(ended: true)
            }
        }
        let file = entry(path)
        SystemNowPlaying.shared.show(player, title: file?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
                                     artist: file?.info?.artist ?? file?.info?.show, picture: file?.info?.thumbnail, isSong: isSong,
                                     controls: .init(play: { [weak self] in self?.setPlaying(true) }, pause: { [weak self] in self?.setPlaying(false) },
                                                     next: { [weak self] in self?.next() }, previous: { [weak self] in self?.previous() }))
        isPlaying = true
        isStarting = true
        Task {
            await keeper.resume(path, for: item)
            // REM  THE HEAD START — his ask 2026-11-09, every client (StartBuffer.swift).
            await StartBuffer.fill(item, player: player)
            guard player.currentItem === item else { return }      // another one is starting now
            isStarting = false
            if isPlaying { player.play() }
        }
    }

    func togglePlay() { setPlaying(!isPlaying) }

    private func setPlaying(_ on: Bool) {
        isPlaying = on
        if !on { player.pause() } else if !isStarting { player.play() }      // a start under way plays by itself
    }

    func skip(_ seconds: Double) {
        let now = player.currentTime().seconds
        player.seek(to: CMTime(seconds: max(0, now + seconds), preferredTimescale: 600))
    }

    /// Asked before moving on — a file unchecked since the queue was made is skipped (PL9).
    var isPlayable: (String) -> Bool = { _ in true }

    func next() { advance(ended: false) }

    /// Shuffle and Repeat decide what comes next (PlayOrder).
    private func advance(ended: Bool) {
        switch order.advance(ended: ended, modes: PlayModes.shared, isPlayable: isPlayable) {
        case .load: load()
        case .replay: isPlaying = true; startOver()
        case .stop: stop()
        }
    }

    /// Back to the start of this one if it has played a few seconds; otherwise the one before.
    func previous() {
        if player.currentTime().seconds > 3 || !order.back(isPlayable: isPlayable) { startOver(); return }
        load()
    }

    /// Plays this one again from its first frame. A paused video goes back to the start and stays paused.
    // REM  PAUSED WHILE IT JUMPS, his 2026-12-08: "fix the missing first subtitle line". Jumping to the start of a PLAYING video
    // REM  lost its first subtitle line in 3 of 6 tries (iPad simulator); paused first, it showed in 6 of 6.
    // REM  `isStarting` keeps the pause out of `isPlaying`, so a Pause pressed during the jump is still obeyed.
    private func startOver() {
        guard !isStarting, let item = player.currentItem else { player.seek(to: .zero); return }
        isStarting = true
        player.pause()
        Task {
            await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            guard player.currentItem === item else { return }      // another one is starting now
            isStarting = false
            if isPlaying { player.play() }
        }
    }

    @ObservationIgnored private var loading = 0

    func stop() {
        loading += 1
        keeper.leave()
        player.pause()
        player.seek(to: .zero)
        saver.stop()
        isStarting = false
        isPlaying = false
        fullScreen = false
        SystemNowPlaying.shared.clear(player)
    }
}

// MARK: - The modules

/// The iPhone's and iPad's modules in Apple's own tab bar (a sidebar too, on the iPad), and the full-screen player.
// REM  MEDIA AND LIBRARY, TWO MODULES — his design, 2026-10-18: "lyceum media and lyceum library? where library is the checkbox
// REM  and playlist management". Media = only what is on THIS device, for playing. Library = the whole library from the
// REM  servers: checkboxes, playlists, folder sync switches — shared by every device.
// REM  APPLE'S TAB BAR REPLACES THE SWIPED PAGES AND THEIR DOTS — amber 2026-12-08 line 003, under his line 013: "apple Human
// REM  Interface Guidelines superceed me so does NO CUSTOM new code for something apple alread provides". The old pager was our
// REM  own code, and its dots covered the page title (line 040). Settings was its last page; it is the gear now.
struct PhoneHome: View {
    let library: MacLibrary
    @State private var player = PhonePlayer()
    @State private var remote = TVRemote.shared
    @Environment(\.scenePhase) private var phase
    @State private var modules = ModuleStore.shared
    /// Line 050: the Library tab's pages, so it can open the page the Apple TV is on (TVPage.swift).
    @State private var libraryNav = LibraryNavigation()
    /// iPad: Apple's own record of what was hidden and moved in the tab bar and sidebar.
    @AppStorage("tabCustomization") private var customization: TabViewCustomization
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Plays a title picked in the system's search from its stopping point, then the rest of its folder (line 016).
    private func openSearchPick() {
        guard let path = library.searchPick, let snapshot = library.snapshot, snapshot.file(at: path) != nil else { return }
        library.searchPick = nil
        player.showingSettings = false
        player.play(path, in: library.playable(snapshot.siblings(of: path)))
    }

    /// Line 026: a title or playlist asked for through Siri or Shortcuts (SiriShortcuts.swift), once the library is here.
    private func openSiriPick() {
        guard let pick = SiriPick.shared.request, let snapshot = library.snapshot, snapshot.file(at: pick.path) != nil else { return }
        SiriPick.shared.request = nil
        player.showingSettings = false
        let queue = library.playable(pick.queue.isEmpty ? snapshot.siblings(of: pick.path) : pick.queue)
        player.play(pick.path, in: queue.contains(pick.path) ? queue : [pick.path])
    }

    var body: some View {
        @Bindable var player = player
        TabView(selection: $player.module) {
            ForEach(isPad ? AppModule.allCases : modules.shown) { module in
                Tab(module.title, systemImage: module.symbol, value: module) {
                    page(module)
                }
                .customizationID(module.rawValue)
                .badge(module == .subscriptions ? PlayedMarks.shared.unwatched(library.snapshot?.subscriptions?.allPaths ?? []) : 0)
            }
        }
        .modifier(WatchMarksKeeper(feed: library.snapshot?.subscriptions))
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization(isPad ? $customization : nil)
        // The module on screen was turned off in Settings: go to the first one left.
        .onChange(of: modules.shown) { _, shown in
            if !isPad, !shown.contains(player.module), let first = shown.first { player.module = first }
        }
        .sheet(isPresented: $player.showingSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("Settings")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { player.showingSettings = false } } }
            }
            // The library goes in for Settings' Sync to This Device section.
            .environment(library)
        }
        .environment(player)
        .environment(library)
        .environment(remote)
        .task { await remote.keepWatching() }
        // LINE 050 — the TV changed tab or page: this device opens the same one, in its own layout.
        .onChange(of: remote.state?.page) { old, new in
            guard remote.target != nil, let new, old?.tab != new.tab || old?.route != new.route else { return }
            follow(new)
        }
        .onChange(of: phase) { if phase == .active { remote.wake() } }
        .onChange(of: library.searchPick, initial: true) { openSearchPick() }
        .onChange(of: library.snapshot?.made) { openSearchPick(); openSiriPick() }
        // Line 026: Siri and Shortcuts (SiriShortcuts.swift).
        .onChange(of: SiriPick.shared.request, initial: true) { openSiriPick() }
        .onChange(of: library.snapshot?.playlists?.keys.sorted()) { MediaworksShortcuts.libraryChanged() }
        // REM  THE iPHONE RELAY for imports (ImportJobs.swift) — while the app is open.
        .task { ImportRelay.shared.start() }
        .onAppear {
            player.isPlayable = { [library] in library.isPlayable($0) }
            player.entry = { [library] in library.snapshot?.file(at: $0) }
            player.playElsewhere = { [remote] path, queue in
                // Your own videos are only on this device, so they play here.
                guard remote.target != nil, !MyVideos.isOwn(path) else { return false }
                remote.playOnTV(path, queue: queue, shuffle: PlayModes.shared.shuffle)
                return true
            }
            // E-012.1 (2): Apple Music starting stops Mediaworks' own player.
            AppleMusicPlayback.shared.stopOthers = { [player] in player.stop() }
            // REM  MW-001: "I chose find your mac and it unintuitively landed here" — land on Settings after that choice.
            if LibrarySource.openSettingsNext {
                LibrarySource.openSettingsNext = false
                player.showingSettings = true
            }
        }
        .fullScreenCover(isPresented: $player.fullScreen) {
            FullScreenPlayer()
                .environment(player)
                .environment(library)
        }
    }

    private func follow(_ page: TVPage) {
        guard let module = AppModule(rawValue: page.tab), isPad || modules.shown.contains(module) else { return }
        player.module = module
        if module == .library { libraryNav.route = page.route }
    }

    @ViewBuilder private func page(_ module: AppModule) -> some View {
        switch module {
        case .media: MacLibraryView(library: library, mediaOnly: true)
        case .library: MacLibraryView(library: library, navigation: libraryNav)
        case .subscriptions: NavigationStack { SubscriptionsList().settingsGear() }
        case .theater: NavigationStack { TheaterPage().settingsGear() }
        case .appleMusic: NavigationStack { AppleMusicView().navigationTitle("Music").settingsGear() }
        }
    }
}

/// The Settings gear at the top of a module. Not shown where there is no PhonePlayer (Only This Device has its own).
private struct SettingsGear: ViewModifier {
    @Environment(PhonePlayer.self) private var player: PhonePlayer?

    func body(content: Content) -> some View {
        content.toolbar {
            if let player {
                ToolbarItem(placement: .topBarLeading) { PlayOnMenu(remote: .shared) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { player.showingSettings = true }
                        .accessibilityIdentifier("settingsGear")
                }
            }
        }
    }
}

extension View {
    func settingsGear() -> some View { modifier(SettingsGear()) }
}

/// The Theater page when no video is full screen: what is playing, and a way back into it — and, when an Apple TV
/// running Lyceum is on the network, the remote for it.
private struct TheaterPage: View {
    @Environment(PhonePlayer.self) private var player
    @Environment(MacLibrary.self) private var library
    @Environment(TVRemote.self) private var remote

    var body: some View {
        if let target = remote.target {
            ScrollView {
                if let tv = remote.state, tv.access == .allowed {
                    RemotePanel(tv: tv)
                } else {
                    VStack(spacing: 18) {
                        Image(systemName: "appletv").font(.system(size: 64)).foregroundStyle(.tint).accessibilityHidden(true)
                        Text(target).font(.lyceumTitle)
                        PlayOnNotice(remote: remote).font(.lyceumBody)
                    }
                    .padding(30)
                    .frame(maxWidth: .infinity)
                }
            }
        } else {
            // Line 023: it scrolls when large text does not fit.
            ViewThatFits(in: .vertical) { phoneTheater; ScrollView { phoneTheater } }
        }
    }

    private var phoneTheater: some View {
        VStack(spacing: 18) {
            Image(systemName: "play.rectangle").font(.system(size: 64)).foregroundStyle(.tint)
            Text("Lyceum Theater").font(.lyceumTitle)
            Text("Build \(BuildStamp.number) · \(BuildStamp.commit)").font(.lyceumBody).foregroundStyle(.secondary).monospacedDigit()
            PlayOnNotice(remote: remote).font(.lyceumBody)
            if let path = player.current {
                let file = library.snapshot?.file(at: path)
                Text(file?.info?.title ?? (path as NSString).lastPathComponent)
                    .font(.lyceumBody).multilineTextAlignment(.center)
                Button("Back to the Video") { player.fullScreen = true }
                    .buttonStyle(.borderedProminent)
            } else if let problem = player.problem {
                Text(problem).font(.lyceumBody).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Text("Open a file in the Library and press Play — from this device's copy, or streamed from your Mac.")
                    .font(.lyceumBody).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - The Apple TV remote (platforms 001 / 001a / 001c)

/// The Squeezebox-style remote: what the TV is playing — poster or album art and tags, from the Mac's library — six
/// buttons that act on the TV in real time, and 👍/👎 (which go to the Mac, the gatekeeper). No picture, no scrubber.
private struct RemotePanel: View {
    let tv: RemoteState
    @Environment(TVRemote.self) private var remote
    @Environment(MacLibrary.self) private var library
    @State private var flash: String?
    @State private var showingToday = false
    @State private var showingScreensaver = false

    var body: some View {
        let file = tv.path.flatMap { library.snapshot?.file(at: $0) }
        VStack(spacing: 20) {
            Label(tv.tvName, systemImage: "appletv").font(.lyceumHeadline)
            Group {
                if let data = file?.info?.thumbnail, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: "play.rectangle").font(.system(size: 80)).foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: 220)
            .overlay { if let flash { Text(flash).font(.system(size: 90)) } }
            if let file {
                VStack(spacing: 4) {
                    Text(file.info?.title ?? file.name).font(.lyceumHeadline).multilineTextAlignment(.center)
                    if let line = [file.info?.artist ?? file.info?.show, file.info?.album, file.info?.year.map(String.init)]
                        .compactMap({ $0 }).joined(separator: " · ") as String?, !line.isEmpty {
                        Text(line).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if let genre = file.info?.genre { Text(genre).foregroundStyle(.secondary) }
                }
                .font(.lyceumBody)
            } else {
                Text("Nothing playing on the TV — open a file in the Library and press Play on \(tv.tvName).")
                    .font(.lyceumBody).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            RemoteStatusLines(tv: tv).font(.lyceumBody)
            HStack(spacing: 26) {
                button("backward.end.fill", "Previous", .previous)
                button("backward.fill", "Rewind", .rewind)
                button("stop.fill", "Stop", .stop)
                button(tv.isPlaying ? "pause.fill" : "play.fill", tv.isPlaying ? "Pause" : "Play", .playPause)
                button("forward.fill", "Fast forward", .forward)
                button("forward.end.fill", "Next", .next)
            }
            .font(.system(size: 30))
            if let path = tv.path {
                HStack(spacing: 40) {
                    Button { library.change(.thumbsUp, path); show("👍") } label: { Image(systemName: "hand.thumbsup") }
                        .accessibilityLabel("Thumbs up")
                    Button { library.change(.thumbsDown, path); show("👎") } label: { Image(systemName: "hand.thumbsdown") }
                        .accessibilityLabel("Thumbs down")
                }
                .font(.system(size: 30))
            }
            HStack(spacing: 16) {
                Button { showingToday = true } label: { Label("Today", systemImage: "calendar") }
                Button { showingScreensaver = true } label: { Label("Screensaver", systemImage: "photo.tv") }
            }
            .buttonStyle(.bordered)
            .tint(.primary)   // the accent color on the gray button fails the contrast check
            .font(.lyceumBody)
            .lineLimit(1)
        }
        .sheet(isPresented: $showingToday) { TodaySheet(remote: remote, snapshot: library.snapshot) }
        .sheet(isPresented: $showingScreensaver) {
            ScreensaverSheet(remote: remote, snapshot: library.snapshot,
                             move: { library.send(CacheRequest(op: .moveItem, path: $0, newName: $1)) },
                             trash: { library.send(CacheRequest(op: .trash, path: $0)) })
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func button(_ symbol: String, _ name: String, _ action: RemoteCommand.Action) -> some View {
        Button { remote.act(action) } label: { Image(systemName: symbol) }
            .accessibilityLabel(name)
    }

    private func show(_ symbol: String) {
        withAnimation { flash = symbol }
        Task { try? await Task.sleep(for: .seconds(0.8)); withAnimation { flash = nil } }
    }
}
#endif
