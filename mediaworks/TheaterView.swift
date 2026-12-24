// REM  Not on Apple TV (no web pages, Quick Look or file panes there) — the TV has its own screen (TVHome).
#if !os(tvOS)
//
//  TheaterView.swift
//  mediaworks
//
//  Theater: plays what you picked in Library — video or audio — and picks up where you
//  left off. On the Mac for now; the same idea as the Apple TV Theater app later.
//

import SwiftUI
import AVKit
import Combine
import UniformTypeIdentifiers

struct TheaterView: View {
    @Environment(LibraryStore.self) private var library
    @State private var player: AVPlayer?
    /// Where each file was left (PlayPositions.swift) — one per player, as Theater makes a player per file.
    @State private var keeper: PositionKeeper?
    @State private var choosingFile = false
    #if os(macOS)
    /// E-012: the muted screensaver behind a song (MusicOverVideo.swift).
    @State private var saver = ScreensaverPlayer()
    #endif

    var body: some View {
        Group {
            if let url = library.nowPlaying, Self.playable(url) {
                VideoPlayer(player: player) { songScreen(url) }
                    .overlay { BufferingBadge() }
                    .overlay(alignment: .center) {
                        if isAudio(url), !hasScreensaver {
                            VStack(spacing: 16) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 72))
                                Text(url.deletingPathExtension().lastPathComponent)
                                    .font(.lyceumTitle)
                                    .multilineTextAlignment(.center)
                            }
                            .foregroundStyle(.white)
                            .allowsHitTesting(false)
                        }
                    }
                    .navigationTitle(url.lastPathComponent)
            } else {
                ContentUnavailableView {
                    Label("Nothing playing", systemImage: "play.rectangle")
                        .font(.lyceumTitle)
                } description: {
                    Text("Open a video or song to play it here.")
                        .font(.lyceumBody)
                } actions: {
                    Button { choosingFile = true } label: { Text("Open…").font(.lyceumBody) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .toolbar {
            // Only while a list is playing.
            if let now = library.nowPlaying, library.theaterQueue.contains(now) {
                ToolbarItemGroup {
                    Button("Previous", systemImage: "backward.end.fill") { library.nowPlaying = library.theaterNeighbor(-1) ?? now }
                        .disabled(library.theaterNeighbor(-1) == nil)
                        .lyceumHelp("Previous — the video before this one in the list")
                    Button("Next", systemImage: "forward.end.fill") { library.nowPlaying = library.theaterNeighbor(1) ?? now }
                        .disabled(library.theaterNeighbor(1) == nil)
                        .lyceumHelp("Next — the video after this one in the list")
                }
            }
            ToolbarItem {
                Button("Open…", systemImage: "folder") { choosingFile = true }
                    .keyboardShortcut("o", modifiers: .command)
                    .lyceumHelp("Open a video or song (⌘O)")
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.audiovisualContent]) { result in
            guard case .success(let url) = result else { return }
            // A file picked from outside the library needs its own sandbox grant.
            _ = url.startAccessingSecurityScopedResource()
            library.nowPlaying = url
        }
        .task(id: library.nowPlaying) { start() }
        // A list plays straight through: when this one ends, the next one starts; after the last, it stops.
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime).receive(on: DispatchQueue.main)) { note in
            guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
            // The last one in the list has no next file to mark it finished, so it is marked here.
            if let now = library.nowPlaying { PlayedMarks.shared.add(PlayPositions.key(now)) }
            if let path = PlaybackToggles.libraryPath(library.nowPlaying) { PlaybackToggles.playedToEnd(path) }   // PlaybackToggles.swift
            if let next = library.theaterNeighbor(1) { library.nowPlaying = next }
        }
        .onDisappear {
            keeper?.leave(); player?.pause()
            #if os(macOS)
            LocalRemoteHost.shared.theaterPlayer = nil
            #endif
            SystemNowPlaying.shared.clear(player)
            #if os(macOS)
            saver.stop()
            #endif
        }
    }

    /// A file on this Mac, or a file in the Lyceum on any server.
    static func playable(_ url: URL) -> Bool {
        #if os(macOS)
        if LyceumPlace.isInside(url) { return true }
        #endif
        return FileManager.default.fileExists(atPath: url.path)
    }

    private var hasScreensaver: Bool {
        #if os(macOS)
        return saver.isShowing
        #else
        return false
        #endif
    }

    /// E-012: under a song's controls, its screensaver with the song's name at the bottom.
    @ViewBuilder
    private func songScreen(_ url: URL) -> some View {
        #if os(macOS)
        if isAudio(url), saver.isShowing {
            ZStack(alignment: .bottomLeading) {
                SongBackdrop(saver: saver)   // E-014: a screensaver or a visualizer
                Text(url.deletingPathExtension().lastPathComponent)
                    .font(.lyceumTitle).foregroundStyle(.white)
                    .shadow(color: .black, radius: 6)
                    .padding(24)
                    .padding(.bottom, 60)
            }
            .allowsHitTesting(false)
        }
        #endif
    }

    private func start() {
        keeper?.leave()
        keeper = nil
        #if os(macOS)
        if let url = library.nowPlaying, Self.playable(url), isAudio(url) { saver.start(forSong: url) } else { saver.stop() }
        // E-012.1 (2): a file starting here stops Apple Music.
        if let url = library.nowPlaying, Self.playable(url) { AppleMusicPlayback.shared.yield() }
        #endif
        guard let url = library.nowPlaying, Self.playable(url) else {
            player = nil
            #if os(macOS)
            LocalRemoteHost.shared.theaterPlayer = nil
            #endif
            return
        }
        #if os(macOS)
        // REM  A LYCEUM FILE streams from the server holding it — checked first if it was unchecked (his rule for playing,
        // REM  2026-10-15: "if a user highlights a media file and pressed play they want to check the sonh before playing").
        if LyceumPlace.isInside(url) {
            player = nil
            Task {
                guard let real = await LyceumPlace.theaterURL(url), library.nowPlaying == url else { return }
                begin(AVPlayer(url: real), key: PlayPositions.key(url))
            }
            return
        }
        #endif
        begin(AVPlayer(url: url), key: PlayPositions.key(url))
    }

    /// Plays from where this file was left (PlayPositions.swift), unless it was barely started or nearly finished.
    private func begin(_ newPlayer: AVPlayer, key: String) {
        #if os(macOS)
        LocalRemoteHost.shared.theaterPlayer = newPlayer   // TMW.001: remotes can drive Theater (LocalRemote.swift)
        LocalRemoteHost.shared.library = library
        #endif
        #if os(macOS)
        // E-014: a song's sound feeds the visualizer behind it.
        if let url = library.nowPlaying, isAudio(url), let item = newPlayer.currentItem { SongSound.shared.tap(item) }
        #endif
        let newKeeper = PositionKeeper(newPlayer)
        keeper = newKeeper
        player = newPlayer
        // 025: Control Center's title and buttons.
        if let url = library.nowPlaying {
            func step(_ way: Int) -> (() -> Void)? {
                guard library.theaterNeighbor(way) != nil else { return nil }
                return { [library] in if let other = library.theaterNeighbor(way) { library.nowPlaying = other } }
            }
            SystemNowPlaying.shared.show(newPlayer, title: url.deletingPathExtension().lastPathComponent, artist: nil, picture: nil, isSong: isAudio(url),
                                         controls: .init(play: { newPlayer.play() }, pause: { newPlayer.pause() }, next: step(1), previous: step(-1)))
        }
        Task {
            if let item = newPlayer.currentItem {
                await newKeeper.resume(key, for: item)
                // REM  THE HEAD START — his ask 2026-11-09, every client (StartBuffer.swift).
                await StartBuffer.fill(item, player: newPlayer)
            }
            guard player === newPlayer else { return }
            newPlayer.play()
        }
    }

    private func isAudio(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false
    }
}
#endif
