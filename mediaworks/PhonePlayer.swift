//
//  PhonePlayer.swift
//  mediaworks
//
//  iPhone and iPad: Library and Theater as two swipeable pages, and the full-screen player for this device's copies.
//
// REM  HIS DESIGN, 2026-10-10 (platforms P01–P09, every line LOCKED):
// REM  · P01 "i want theater and library to be swipable between the two" — two pages side by side.
// REM  · P02 a playing video is full screen, nothing on top until touched.
// REM  · P03 LONG PRESS = landscape while the phone stays rotation-locked in portrait: "i keep my iphone locked in portrait
// REM    but i like watching videos in landscape ... i may only watch one or two videos a week." Leaving the video puts the
// REM    app back in portrait; the phone's own lock is never touched.
// REM  · P04 a quick tap shows the controls · P07 the remote's six buttons |< << ■ ▶︎/❚❚ >> >| plus a thin scrubber,
// REM    hiding again after ~3 s · P05/P08 👍/👎 in a top corner of that overlay, flashing large when tapped.
// REM  · P06 the page swipe is off while a video is full screen; SWIPE DOWN leaves it · P09 double-tap left/right = 10 s.
// REM  It plays what is ON THIS DEVICE (the synced copy, 002c). Streaming from the Mac (N05) is not built yet.
//

#if os(iOS)
import SwiftUI
import AVFoundation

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
    /// E-012.1: the muted screensaver behind a song (MusicOverVideo.swift).
    let saver = ScreensaverPlayer()
    /// The same stats watch as the TV's, without a panel — its events go to the Mac's Playback Log (PlaybackLog.swift).
    @ObservationIgnored let stats = PlaybackStats()
    private(set) var isPlaying = false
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
        keeper.leave()
        AppleMusicPlayback.shared.yield()
        // REM  E-012.1 — a song gets a screensaver behind it; a video plays alone.
        if let song = ScreensaverPairing.shared.song(path) { saver.start(info: song.info) } else { saver.stop() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        // REM  YOUR OWN VIDEOS (amber 004.1, his 2026-11-09 "videos i put on my self should play") play from My Videos.
        let local = MyVideos.url(forPlayerPath: path) ?? DeviceSync.localURL(path)
        if FileManager.default.fileExists(atPath: local.path) {
            start(local, path)
        } else {
            Task {
                if let url = await MacLibrary.playURL(path) { start(url, path) }   // E-013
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
            MainActor.assumeIsolated { self.advance(ended: true) }
        }
        isPlaying = true
        Task {
            await keeper.resume(path, for: item)
            // REM  THE HEAD START — his ask 2026-11-09, every client (StartBuffer.swift).
            await StartBuffer.fill(item, player: player)
            guard player.currentItem === item, isPlaying else { return }
            player.play()
        }
    }

    func togglePlay() {
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle()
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
        case .replay: player.seek(to: .zero); player.play(); isPlaying = true
        case .stop: stop()
        }
    }

    /// Back to the start of this one if it has played a few seconds; otherwise the one before.
    func previous() {
        if player.currentTime().seconds > 3 || !order.back(isPlayable: isPlayable) { player.seek(to: .zero); return }
        load()
    }

    func stop() {
        keeper.leave()
        player.pause()
        player.seek(to: .zero)
        saver.stop()
        isPlaying = false
        fullScreen = false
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
        .onChange(of: phase) { if phase == .active { remote.wake() } }
        .onChange(of: library.searchPick, initial: true) { openSearchPick() }
        .onChange(of: library.snapshot?.made) { openSearchPick() }
        // REM  THE iPHONE RELAY for imports (ImportJobs.swift) — while the app is open.
        .task { ImportRelay.shared.start() }
        .onAppear {
            player.isPlayable = { [library] in library.isPlayable($0) }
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

    @ViewBuilder private func page(_ module: AppModule) -> some View {
        switch module {
        case .media: MacLibraryView(library: library, mediaOnly: true)
        case .library: MacLibraryView(library: library)
        case .subscriptions: NavigationStack { SubscriptionsList().settingsGear() }
        case .theater: NavigationStack { TheaterPage().settingsGear() }
        case .appleMusic: NavigationStack { AppleMusicView().navigationTitle("Apple Music").settingsGear() }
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
            phoneTheater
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

// MARK: - Full screen

struct FullScreenPlayer: View {
    @Environment(PhonePlayer.self) private var player
    @Environment(MacLibrary.self) private var library
    @State private var controls = false
    @State private var hideTask: Task<Void, Never>?
    @State private var landscape = false
    @State private var flash: String?
    @State private var position: Double = 0
    @State private var length: Double = 1
    @State private var scrubbing = false
    @State private var drag: CGFloat = 0
    /// How far the video has followed a sideways swipe (👍 / 👎).
    @State private var slide: CGFloat = 0
    private var modes: PlayModes { .shared }

    var body: some View {
        GeometryReader { space in
            ZStack {
                Color.black.ignoresSafeArea()
                PlayerLayer(player: player.player).ignoresSafeArea()
                // E-012.1: a song's screensaver, with the song's name at the bottom while the controls are hidden.
                if player.saver.isShowing {
                    ZStack(alignment: .bottomLeading) {
                        SongBackdrop(saver: player.saver).ignoresSafeArea()   // E-014: a screensaver or a visualizer
                        if !controls, let current = player.current {
                            Text(((current as NSString).lastPathComponent as NSString).deletingPathExtension)
                                .font(.lyceumTitle).foregroundStyle(.white)
                                .shadow(color: .black, radius: 6)
                                .padding(24)
                        }
                    }
                    .allowsHitTesting(false)
                }
                BufferingBadge()
                // Double-tap halves (P09) and the single tap (P04) — one layer, so each gesture has the whole screen.
                HStack(spacing: 0) {
                    tapZone(back: true)
                    tapZone(back: false)
                }
                if controls { overlay }
                if let flash {
                    Text(flash).font(.system(size: 120)).transition(.scale.combined(with: .opacity))
                }
            }
            .offset(x: slide, y: max(0, drag))
            // P06: swipe down leaves the full-screen video.
            // REM  SWIPE RIGHT 👍, SWIPE LEFT 👎 — his words, 2026-10-17, about the corner buttons: "that is too intense i just
            // REM  want to swipr right or swipe left to thumbs up or thumbs down". Sideways must clearly beat up-and-down, so a
            // REM  slanted swipe down still closes the video.
            // REM  THE VIDEO MOVES WITH THE FINGER, AND A RATED ONE GOES — his catch, 2026-10-17: "it doesnt move or animate a
            // REM  swipe and it accepts the thumbs down without the animation feedback after accepting thumbs up or thumbs
            // REM  down it is upposed to uncheck and move to the next song". Sideways follows the finger; past the line the
            // REM  video slides off that side, the rating goes to the Mac, the file is unchecked, and the next one slides in.
            // REM  (The TV's ▲/▼ with Media File Processing on.)
            .gesture(DragGesture(minimumDistance: 30)
                .onChanged { value in
                    let across = value.translation.width, down = value.translation.height
                    if abs(across) > abs(down) { slide = across; drag = 0 }
                    else if down > 0 && abs(across) < 80 { drag = down; slide = 0 }
                }
                .onEnded { value in
                    let across = value.translation.width, down = value.translation.height
                    if abs(across) > 80 && abs(across) > abs(down) * 2, let path = player.current {
                        rate(up: across > 0, path, width: space.size.width)
                    } else {
                        if down > space.size.height * 0.2 && abs(across) < 80 { leave() }
                        withAnimation(.spring(duration: 0.25)) { slide = 0 }
                    }
                    withAnimation { drag = 0 }
                })
            // P03: long press flips landscape / portrait, whatever the phone's own rotation lock says.
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in setLandscape(!landscape) })
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            // The scrubber follows the video twice a second.
            while !Task.isCancelled {
                if !scrubbing {
                    position = player.player.currentTime().seconds.isFinite ? player.player.currentTime().seconds : 0
                    if let total = player.player.currentItem?.duration.seconds, total.isFinite, total > 0 { length = total }
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onDisappear { setLandscape(false) }
    }

    private func tapZone(back: Bool) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { player.skip(back ? -10 : 10); show(flash: back ? "⏪" : "⏩") }
            // REM  ONE TAP BRINGS THE CONTROLS; WITH THEM UP, A TAP ANYWHERE PAUSES OR PLAYS — his words, 2026-10-17: "tap once to
            // REM  bring up controls and tap anywhere to pause or play". Paused, the controls stay up; playing, they hide after ~3 s.
            .onTapGesture {
                guard controls else { showControls(); return }
                player.togglePlay()
                show(flash: player.isPlaying ? "▶︎" : "⏸︎")
                if player.isPlaying { showControls() } else { hideTask?.cancel() }
            }
    }

    /// The overlay a tap brings up: 👍/👎 top corner, the six buttons and the scrubber at the bottom.
    private var overlay: some View {
        VStack {
            HStack {
                Button { leave() } label: { Image(systemName: "chevron.down") }
                    .accessibilityLabel("Close the video")
                Spacer()
                // REM  SHUFFLE and REPEAT (2026-10-14) — his "play them at random shuffle repeat one or all". Lit when on;
                // REM  Repeat steps Off → All → One.
                Button { player.setShuffle(!modes.shuffle); showControls() } label: {
                    Image(systemName: "shuffle").foregroundStyle(modes.shuffle ? Color.accentColor : .white.opacity(0.5))
                }
                .accessibilityLabel(modes.shuffle ? "Shuffle on" : "Shuffle off")
                Button { modes.repeatMode = modes.repeatMode.next; showControls() } label: {
                    Image(systemName: modes.repeatMode.symbol).foregroundStyle(modes.repeatMode == .off ? .white.opacity(0.5) : Color.accentColor)
                }
                .accessibilityLabel(modes.repeatMode.title)
                if let path = player.current {
                    Button { library.change(.thumbsUp, path); show(flash: "👍") } label: { Image(systemName: "hand.thumbsup") }
                        .accessibilityLabel("Thumbs up")
                    Button { library.change(.thumbsDown, path); show(flash: "👎") } label: { Image(systemName: "hand.thumbsdown") }
                        .accessibilityLabel("Thumbs down")
                }
            }
            .font(.system(size: 28))
            .padding(20)
            Spacer()
            VStack(spacing: 14) {
                Slider(value: $position, in: 0...max(length, 1)) { editing in
                    scrubbing = editing
                    if !editing { player.player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
                    showControls()
                }
                .tint(.white)
                HStack(spacing: 30) {
                    Button { player.previous(); showControls() } label: { Image(systemName: "backward.end.fill") }
                        .accessibilityLabel("Previous")
                    Button { player.skip(-10); showControls() } label: { Image(systemName: "backward.fill") }
                        .accessibilityLabel("Rewind")
                    Button { leave(stop: true) } label: { Image(systemName: "stop.fill") }
                        .accessibilityLabel("Stop")
                    Button { player.togglePlay(); showControls() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    Button { player.skip(10); showControls() } label: { Image(systemName: "forward.fill") }
                        .accessibilityLabel("Fast forward")
                    Button { player.next(); showControls() } label: { Image(systemName: "forward.end.fill") }
                        .accessibilityLabel("Next")
                }
                .font(.system(size: 30))
            }
            .padding(24)
            // REM  LIQUID GLASS (roadmap 015, LOCKED: "Liquid Glass front end") — the control strip floats on glass, as
            // REM  Apple's own player does, instead of a flat dark band; a light dark tint keeps white controls readable
            // REM  over a bright picture.
            .glassEffect(.regular.tint(.black.opacity(0.25)), in: .rect(cornerRadius: 28))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private func showControls() {
        controls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, !scrubbing { withAnimation { controls = false } }
        }
    }

    private func hide() { hideTask?.cancel(); withAnimation { controls = false } }

    /// 👍 or 👎: the rating and the uncheck go to the Mac, the video slides off its side, and the next one comes in.
    private func rate(up: Bool, _ path: String, width: CGFloat) {
        library.change(up ? .thumbsUp : .thumbsDown, path)
        if up { library.change(.uncheck, path) }        // 👎 unchecks by itself
        show(flash: up ? "👍" : "👎")
        withAnimation(.easeIn(duration: 0.22)) { slide = up ? width : -width }
        Task {
            try? await Task.sleep(for: .milliseconds(230))
            player.next()
            slide = up ? -width : width
            withAnimation(.easeOut(duration: 0.25)) { slide = 0 }
        }
    }

    private func show(flash symbol: String) {
        withAnimation { flash = symbol }
        Task { try? await Task.sleep(for: .seconds(0.8)); withAnimation { flash = nil } }
    }

    private func leave(stop: Bool = false) {
        setLandscape(false)
        if stop { player.stop() } else { player.fullScreen = false }
    }

    /// Asks the system to turn the app's screen — this works while the phone itself is rotation-locked.
    private func setLandscape(_ on: Bool) {
        landscape = on
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: on ? .landscapeRight : .portrait))
    }
}

/// The video itself, drawn by AVPlayerLayer — no system controls, so the tap overlay is the only one.
private struct PlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    // REM  NO BLACK BARS — his "i dont want to see black bars", 11-14 (FillVideo.swift).
    func makeUIView(context: Context) -> FillVideoView {
        let view = FillVideoView()
        view.player = player
        return view
    }

    func updateUIView(_ view: FillVideoView, context: Context) { view.player = player }
}
#endif
