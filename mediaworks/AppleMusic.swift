// REM  Apple Music under the video — amber E-012.1 (2). His yes 2026-11-14: "both?" → "yes build it" — STATIONS (like Tally
// REM  Matrix Clock) and HIS PLAYLISTS (from the Apple Music library of the Apple ID the device is signed in to).
//
//  AppleMusic.swift
//  mediaworks
//
// REM  WHY STREAMING: his pre-iPhone purchases come down from Apple as FairPlay .m4p (checked on Lab A 2026-11-14: "drms",
// REM  "sinf", bought 2006-06-05), which no player but Apple's Music app can open as a file. MusicKit's ApplicationMusicPlayer
// REM  plays Apple Music itself — protected songs included — inside Mediaworks. (His CD plan covers the files.)
// REM  WHICH ACCOUNT: each device's own Apple ID — Lab A and its Apple TV navyd1ver, Lab B and its Apple TV his @mac.com ID.
// REM  ALBUM ART, NO VIDEO (line 037, his yes 2026-12-11: "it doesnt want the video or visualizers and im okay with that"). On his
// REM  Apple TV each song stopped within a second and the video behind it froze. Apple Music shows the song's album art on every
// REM  device; videos and visualizers stay with the library's own songs.
// REM  ONE PLAYER AT A TIME: starting Apple Music stops Mediaworks' own player (stopOthers, set per platform), and playing a
// REM  Mediaworks file stops Apple Music (yield()).
// REM  NEEDS ON APPLE'S SIDE: MusicKit turned on for the app ID (com.lyceum.mediaworks) in the developer account. Until then
// REM  Apple refuses the requests, and the page says so in plain words — nothing here fakes a list.
//

import SwiftUI
import MusicKit
import AVFoundation

@MainActor
@Observable
final class AppleMusicPlayback {
    static let shared = AppleMusicPlayback()

    enum Access { case unknown, allowed, denied }
    private(set) var access = Access.unknown
    private(set) var loading = false
    private(set) var personal: Station?
    private(set) var recentStations: [Station] = []
    private(set) var foundStations: [Station] = []
    private(set) var playlists: [MusicKit.Playlist] = []
    /// Why the last load or play failed, in his words-level English — nil when all went well.
    private(set) var problem: String?
    // REM  NOTHING PLAYED AND NOTHING SAID WHY — his report 2026-12-07 on the Apple TV (relayed by Grok). A failed play wrote its
    // REM  reason at the TOP of the page, out of sight from a station or playlist further down. Now a failed play is an
    // REM  alert, the picked row shows it is starting, and the page checks first whether this device can stream at all.
    /// Why the last pick didn't play — shown as an alert.
    var playProblem: String?
    /// Why this device can't stream Apple Music at all (no subscription, Music app never opened) — nil when it can.
    private(set) var cannotStream: String?
    /// The station or playlist being started.
    private(set) var starting: MusicItemID?

    /// The station or playlist playing — nil when Apple Music is stopped.
    private(set) var playingName: String?
    private(set) var songTitle: String?
    private(set) var songArtist: String?
    private(set) var isPlaying = false
    // REM  IT PLAYS, THEN PAUSES BY ITSELF, his Apple TV 2026-12-08 (line 037, build 333): "the apple music plays fast enough to
    // REM  pause", a music note on a black screen and no word of why. A pause in the first seconds that nobody asked for is now
    // REM  said on the song's screen, and goes to the Mac's Playback Log with what the player knew. It is not started again by
    // REM  itself: the remote's own Play/Pause button goes straight to Apple Music and looks the same from here.
    /// Said on the song's screen when Apple Music paused right after it started.
    private(set) var pausedItself: String?
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var quietChecks = 0
    /// The screen with the screensaver behind the song.
    var fullScreen = false
    /// The playing song's album art, from Apple.
    private(set) var art: Artwork?

    /// Stops Mediaworks' own player before Apple Music starts — set by each platform's home screen.
    @ObservationIgnored var stopOthers: () -> Void = {}
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var lastEntry: String?

    private var player: ApplicationMusicPlayer { .shared }

    private init() {}

    // MARK: Lists

    /// Asks once for Apple Music access, then loads the stations and playlists.
    func open() async {
        var status = MusicAuthorization.currentStatus
        if status == .notDetermined { status = await MusicAuthorization.request() }
        access = status == .authorized ? .allowed : .denied
        guard access == .allowed, !loading else { return }
        await load()
    }

    func load() async {
        loading = true
        defer { loading = false }
        problem = nil
        cannotStream = await Self.streamingProblem()
        do {
            let found = try await MusicLibraryRequest<MusicKit.Playlist>().response().items
            playlists = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            problem = Self.explain(error, doing: "read your playlists")
        }
        if let recent = try? await MusicRecentlyPlayedRequest<Station>().response().items {
            recentStations = Array(recent)
        }
        personal = try? await Self.personalStation()
    }

    /// Stations in Apple Music matching a word, like "Jazz" or "New Age".
    func search(_ term: String) async {
        let word = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { foundStations = []; return }
        do {
            var request = MusicCatalogSearchRequest(term: word, types: [Station.self])
            request.limit = 15
            foundStations = Array(try await request.response().stations)
            if foundStations.isEmpty { problem = "No stations found for \u{201C}\(word)\u{201D}." } else { problem = nil }
        } catch {
            problem = Self.explain(error, doing: "search for stations")
        }
    }

    /// Your own station, made by Apple Music from what you play (the same request Tally Matrix Clock makes).
    private static func personalStation() async throws -> Station? {
        guard let url = URL(string: "https://api.music.apple.com/v1/me/stations?filter[identity]=personal") else { return nil }
        let data = try await MusicDataRequest(urlRequest: URLRequest(url: url)).response().data
        struct Reply: Decodable { struct Item: Decodable { let id: String }; let data: [Item] }
        guard let id = try JSONDecoder().decode(Reply.self, from: data).data.first?.id else { return nil }
        return try await MusicCatalogResourceRequest<Station>(matching: \.id, equalTo: MusicItemID(id)).response().items.first
    }

    /// Asks Apple whether this device's Apple ID can stream. Nil when it can, or when Apple gave no clear answer.
    // REM  .privacyAcknowledgementRequired is Apple's name for "the Music app hasn't been opened and accepted on this device".
    // REM  The same cause kept Tally Matrix Clock silent on one Apple TV in March 2026; opening Music there fixed it.
    private static func streamingProblem() async -> String? {
        do {
            return try await MusicSubscription.current.canPlayCatalogContent ? nil
                : "The Apple ID on this device has no active Apple Music subscription, so stations and Apple Music songs can't play here. Check the account in the Music app."
        } catch MusicSubscription.Error.privacyAcknowledgementRequired {
            return openMusicFirst
        } catch {
            return nil
        }
    }

    private static let openMusicFirst = "Open the Music app on this device once, sign in and accept its welcome screen. Then come back here."

    private static func explain(_ error: Error, doing what: String) -> String {
        "Apple Music couldn't \(what). Check that this device is signed in to Apple Music and online. (\(error.localizedDescription))"
    }

    // MARK: Playing

    func play(_ station: Station) async { await start(station.name, station.id) { $0.queue = [station] } }
    func play(_ playlist: MusicKit.Playlist) async { await start(playlist.name, playlist.id) { $0.queue = [playlist] } }
    /// A playlist from a song on (05.019): its songs in order from that song, or from the top; shuffled when asked.
    func play(_ playlist: MusicKit.Playlist, tracks: [Track], startingAt track: Track? = nil, shuffled: Bool = false) async {
        guard !tracks.isEmpty else { return }
        await start(playlist.name, playlist.id) {
            $0.queue = ApplicationMusicPlayer.Queue(for: tracks, startingAt: track)
            $0.state.shuffleMode = shuffled ? .songs : .off
        }
    }

    // REM  LINE 011.05 — CryoTunes' stations, found the way CryoTunes finds them (its MusicPlaybackManager.play(station:)):
    // REM  by Apple's station ID, else by searching stations, playlists or albums in the order the station names. A year
    // REM  channel plays only a playlist whose name holds its own year (CryoTunes A-180: "2026" never plays for "1996").
    // REM  Sound Machine and Focus repeat, as in CryoTunes. Nothing found → the alert says so; nothing else plays instead.
    // REM  FOUND IN THE APPLE TV SIMULATOR 2026-12-10 (build 354): a failed pick inside a CryoTunes list said nothing — the alert
    // REM  hung on the Apple Music page underneath. The list on top now shows the alert and the song screen itself.
    /// A CryoTunes station list is on screen, on top of the Apple Music page.
    var cryoListOpen = false
    /// The CryoTunes station being looked up — its row shows a spinner.
    private(set) var startingCryo: MusicStationOption?

    func play(_ cryo: MusicStationOption) async {
        guard cryo != .none, startingCryo == nil, starting == nil else { return }
        startingCryo = cryo
        defer { startingCryo = nil }
        do {
            guard let item = try await Self.find(cryo) else {
                playProblem = cryo.decade != nil
                    ? "Apple Music has no \(cryo.rawValue) playlist right now, so nothing is playing."
                    : "Apple Music couldn't find \(cryo.displayName) right now, so nothing is playing."
                return
            }
            let name = cryo.displayName
            player.state.repeatMode = cryo.shouldRepeat ? .all : .none
            switch item {
            case .station(let station): await start(name, station.id) { $0.queue = [station] }
            case .playlist(let list): await start(name, list.id) { $0.queue = [list] }
            case .album(let album): await start(name, album.id) { $0.queue = [album] }
            }
        } catch {
            cannotStream = await Self.streamingProblem()
            playProblem = cannotStream ?? Self.explain(error, doing: "find \(cryo.displayName)")
        }
    }

    private enum CryoItem { case station(Station), playlist(MusicKit.Playlist), album(Album) }

    private static func find(_ cryo: MusicStationOption) async throws -> CryoItem? {
        if cryo == .personalStation { return try await personalStation().map(CryoItem.station) }
        let term = cryo.searchTerm
        if cryo.decade != nil {
            var request = MusicCatalogSearchRequest(term: term, types: [MusicKit.Playlist.self])
            request.limit = 25
            let lists = try await request.response().playlists
            return lists.first { names(cryo.rawValue, in: $0.name) }.map(CryoItem.playlist)
        }
        func station() async throws -> CryoItem? {
            var request = MusicCatalogSearchRequest(term: term, types: [Station.self])
            request.limit = 1
            return try await request.response().stations.first.map(CryoItem.station)
        }
        func playlist() async throws -> CryoItem? {
            var request = MusicCatalogSearchRequest(term: term, types: [MusicKit.Playlist.self])
            request.limit = 1
            return try await request.response().playlists.first.map(CryoItem.playlist)
        }
        func album() async throws -> CryoItem? {
            var request = MusicCatalogSearchRequest(term: term, types: [Album.self])
            request.limit = 1
            return try await request.response().albums.first.map(CryoItem.album)
        }
        switch cryo.searchType {
        case .stationByID:
            if let id = cryo.stationID,
               let found = try await MusicCatalogResourceRequest<Station>(matching: \.id, equalTo: MusicItemID(id)).response().items.first {
                return .station(found)
            }
            return try await station()
        case .stationFirst: if let found = try await station() { return found }; return try await playlist()
        case .stationOnly: return try await station()
        case .playlistFirst: if let found = try await playlist() { return found }; return try await station()
        case .albumFirst: if let found = try await album() { return found }; return try await playlist()
        }
    }

    /// True when `text` holds `year` with no digit right before or after it — "Hits of 1996" yes, "19961" or "2026" no.
    nonisolated static func names(_ year: String, in text: String) -> Bool {
        var from = text.startIndex
        while let hit = text.range(of: year, range: from..<text.endIndex) {
            let before = hit.lowerBound == text.startIndex ? nil : text[text.index(before: hit.lowerBound)]
            let after = hit.upperBound == text.endIndex ? nil : text[hit.upperBound]
            if !(before?.isNumber ?? false), !(after?.isNumber ?? false) { return true }
            from = text.index(after: hit.lowerBound)
        }
        return false
    }

    private func start(_ name: String, _ id: MusicItemID, queue: (ApplicationMusicPlayer) -> Void) async {
        guard starting == nil else { return }
        starting = id
        defer { starting = nil }
        stopOthers()
        #if !os(macOS)
        // REM  SHARED, NOT TAKEN (line 037): Apple Music plays outside the app, so Mediaworks must not hold the sound for itself. His
        // REM  Apple TV, 2026-12-11, build 364: the log said "State interrupted" 0.8 s in. stop() takes the sound back for videos.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        #endif
        pausedItself = nil
        queue(player)
        do {
            try await player.prepareToPlay()
            try await player.play()
            problem = nil
            playingName = name
            isPlaying = true
            lastEntry = nil
            startedAt = .now
            quietChecks = 0
            fullScreen = true
            keepWatching()
        } catch {
            cannotStream = await Self.streamingProblem()
            #if !os(macOS)
            if playingName == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
            #endif
            playProblem = cannotStream ?? "\(Self.explain(error, doing: "play \(name)")) If it keeps happening, open the Music app on this device and play a song there first."
        }
    }

    func togglePlay() {
        startedAt = .distantPast        // from here on a pause is yours
        pausedItself = nil
        if isPlaying { player.pause(); isPlaying = false }
        else { Task { try? await player.play(); isPlaying = true } }
    }

    func next() { Task { try? await player.skipToNextEntry() } }

    func stop() {
        player.stop()
        watch?.cancel(); watch = nil
        art = nil
        isPlaying = false
        playingName = nil; songTitle = nil; songArtist = nil
        fullScreen = false
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)     // no longer shared
        #endif
    }

    /// A Mediaworks file is about to play — Apple Music steps aside.
    func yield() { if playingName != nil { stop() } }

    /// Once a second: is it playing, and has the song changed?
    private func keepWatching() {
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Three checks in a row without sound, in the first 15 seconds, is a pause nobody asked for.
    private func noticePause() {
        if isPlaying { quietChecks = 0; pausedItself = nil; return }
        let after = Date.now.timeIntervalSince(startedAt)
        guard after < 15, pausedItself == nil else { return }
        quietChecks += 1
        guard quietChecks >= 3 else { return }
        pausedItself = "Apple Music paused right after it started. Press Play to try again."
        #if !os(macOS)
        let session = AVAudioSession.sharedInstance()
        let out = session.currentRoute.outputs.map(\.portName).joined(separator: ", ")
        PlaybackLogSender.send(file: "Apple Music: \(playingName ?? "?")", at: player.playbackTime,
                               text: "Paused by itself \(Int(after)) s after it started. State \(player.state.playbackStatus), song \(player.queue.currentEntry?.title ?? "none"), "
                                   + "other sound \(session.isOtherAudioPlaying ? "yes" : "no"), output \(out.isEmpty ? "none" : out)")
        #endif
    }

    private func check() {
        isPlaying = player.state.playbackStatus == .playing
        noticePause()
        guard let entry = player.queue.currentEntry else { return }
        if art != entry.artwork { art = entry.artwork }     // it can arrive after the song does
        guard entry.id != lastEntry else { return }
        lastEntry = entry.id
        songTitle = entry.title
        songArtist = entry.subtitle
    }
}

// MARK: - The Apple Music page

/// Stations and your playlists. Picking one plays it, with its album art.
struct AppleMusicView: View {
    @State private var music = AppleMusicPlayback.shared
    @State private var term = ""

    var body: some View {
        @Bindable var music = music
        Group {
            #if os(macOS)
            // The Mac shows the song screen in place of the lists; Back to Lists returns.
            if music.fullScreen, music.playingName != nil { AppleMusicScreen() } else { lists }
            #else
            // While a CryoTunes list is pushed on top, that list shows the song screen and the alert (see CryoStationList).
            lists.fullScreenCover(isPresented: Binding(get: { music.fullScreen && !music.cryoListOpen }, set: { music.fullScreen = $0 })) {
                AppleMusicScreen()
            }
            #endif
        }
        .task { await music.open() }
        .alert("Apple Music Didn't Play", isPresented: Binding(get: { music.playProblem != nil && !music.cryoListOpen },
                                                             set: { if !$0 { music.playProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(music.playProblem ?? "")
        }
    }

    private var lists: some View {
        Form {
            if music.access == .denied {
                Section {
                    Text(Self.deniedText).foregroundStyle(.secondary)
                }
            }
            if let name = music.playingName {
                Section {
                    Button { music.fullScreen = true } label: {
                        Label("Now Playing — \(music.songTitle ?? name)", systemImage: "music.note.tv")
                    }
                    Button("Stop", systemImage: "stop.fill") { music.stop() }
                }
            }
            if let why = music.cannotStream {
                Section { Label(why, systemImage: "exclamationmark.triangle") }
            }
            if let problem = music.problem {
                Section { Text(problem).foregroundStyle(.secondary) }
            }
            if music.access == .allowed {
                Section {
                    if let mine = music.personal {
                        stationButton(mine, label: "Your Station")
                    }
                    ForEach(music.recentStations, id: \.id) { stationButton($0) }
                    TextSizeRow {
                        TextField("Find a station, like Jazz or New Age", text: $term)
                            .onSubmit { Task { await music.search(term) } }
                        Button("Find", systemImage: "magnifyingglass") { Task { await music.search(term) } }
                            .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(music.foundStations, id: \.id) { stationButton($0) }
                } header: {
                    Text("Stations").font(.lyceumHeadline)
                }
                CryoStationsSection()      // line 011.05
                Section {
                    if music.playlists.isEmpty, !music.loading {
                        Text("No playlists in this Apple ID's Apple Music library.").foregroundStyle(.secondary)
                    }
                    ForEach(music.playlists, id: \.id) { list in
                        // REM  Amber 05.019: a row opens the playlist (AppleMusicPlaylist.swift) instead of playing at once.
                        NavigationLink { AppleMusicPlaylistPage(playlist: list) } label: {
                            AppleMusicPlaylistRow(playlist: list, starting: music.starting == list.id)
                        }
                    }
                } header: {
                    Text("Your Playlists").font(.lyceumHeadline)
                }
            }
            if music.loading { ProgressView("Loading Apple Music…") }
        }
        .formStyle(.grouped)
        .font(.lyceumBody)
    }

    private func stationButton(_ station: Station, label: String? = nil) -> some View {
        Button { Task { await music.play(station) } } label: {
            rowLabel(label ?? station.name, "dot.radiowaves.left.and.right", station.id)
        }
    }

    /// The row's name, with a spinner while it is starting.
    private func rowLabel(_ name: String, _ symbol: String, _ id: MusicItemID) -> some View {
        HStack {
            Label(name, systemImage: symbol)
            if music.starting == id {
                Spacer()
                ProgressView().accessibilityLabel("Starting")
            }
        }
    }

    private static var deniedText: String {
        #if os(macOS)
        "Apple Music is off for Mediaworks. Turn it on in System Settings → Privacy & Security → Media & Apple Music."
        #elseif os(tvOS)
        "Apple Music is off for Mediaworks. Turn it on in Settings → Apps → Mediaworks."
        #else
        "Apple Music is off for Mediaworks. Turn it on in Settings → Apps → Mediaworks → Media & Apple Music."
        #endif
    }
}

// MARK: - The song screen

/// The album art, the song's name, and the controls.
struct AppleMusicScreen: View {
    @State private var music = AppleMusicPlayback.shared
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var playButton: some View {
        Button(music.isPlaying ? "Pause" : "Play", systemImage: music.isPlaying ? "pause.fill" : "play.fill") { music.togglePlay() }
            .fixedSize()
    }
    private var nextButton: some View { Button("Next", systemImage: "forward.end.fill") { music.next() }.fixedSize() }
    private var stopButton: some View { Button("Stop", systemImage: "stop.fill") { music.stop() }.fixedSize() }
    private var backButton: some View { Button("Back to Lists", systemImage: "list.bullet") { music.fullScreen = false }.fixedSize() }
    private var buttonRow: some View {
        HStack(spacing: 24) { playButton; nextButton; stopButton; backButton }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                // The art takes the room the words and buttons leave, so nothing covers it on any screen.
                GeometryReader { room in
                    Group {
                        if let art = music.art {
                            ArtworkImage(art, width: min(room.size.width, room.size.height))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            Image(systemName: "music.note").font(.system(size: 120)).foregroundStyle(.white.opacity(0.4))
                        }
                    }
                    .frame(width: room.size.width, height: room.size.height)
                    .accessibilityHidden(true)
                }
                if let title = music.songTitle {
                    Text(title).font(.lyceumTitle)
                    if let artist = music.songArtist { Text(artist).font(.lyceumHeadline) }
                }
                if let name = music.playingName { Text(name).font(.lyceumBody).opacity(0.8) }
                if let words = music.pausedItself {
                    Label(words, systemImage: "exclamationmark.triangle.fill").font(.lyceumBody).accessibilityIdentifier("pausedItself")
                }
                // REM  HIS WORD 11-15 "yes fix the buttons": on an iPhone the four labels broke mid-word ("Pau se", "Ne xt",
                // REM  "Sto p" — his TestFlight screenshot, build 297). Labels never wrap now, and a narrow iPhone gets
                // REM  two rows of two. Not ViewThatFits — see the Commander toolbar note (it builds both rows).
                Group {
                    #if os(iOS)
                    if sizeClass == .compact {
                        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 16) {
                            GridRow { playButton; nextButton }
                            GridRow { stopButton; backButton }
                        }
                    } else {
                        buttonRow
                    }
                    #else
                    buttonRow
                    #endif
                }
                .font(.lyceumBody)
                .lineLimit(1)
            }
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 6)
            .padding(40)
        }
        #if os(tvOS)
        .onExitCommand { music.fullScreen = false }
        #endif
    }
}
