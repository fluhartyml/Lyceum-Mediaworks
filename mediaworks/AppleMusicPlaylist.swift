//
//  AppleMusicPlaylist.swift
//  mediaworks
//
//  One Apple Music playlist: its songs, with Play and Shuffle, the way Apple's own Music app shows one.
//
// REM  Amber 05.019 LOCKED (Michael, Dec 13): "playlists dont list the song count and if you select one it plays automatically without
// REM  showing the playlist to choose what song you start at". (1) each playlist row shows its song count; (2) a row opens the playlist,
// REM  Play and Shuffle at the top, the songs below; (3) a song starts the playlist from that song. "can you rearrange songs and remove
// REM  only from the playlist?" — yes, on iPhone and iPad, for a playlist that is yours: the standard Edit button gives drag to reorder
// REM  and swipe to Remove from Playlist, written back with MusicLibrary.edit (the song stays in the library). His 5:19 PM: view only is
// REM  fine on Apple TV and Mac. Apple-made playlists cannot be changed by any app.
//

import SwiftUI
import MusicKit

/// A playlist row's label: the name on the left, the song count on the right.
struct AppleMusicPlaylistRow: View {
    let playlist: MusicKit.Playlist
    let starting: Bool
    @State private var count: Int?

    var body: some View {
        HStack {
            Label(playlist.name, systemImage: "music.note.list")
            Spacer()
            if starting { ProgressView().accessibilityLabel("Starting") }
            if let count {
                Text(count.formatted())
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel(count == 1 ? "1 song" : "\(count) songs")
            }
        }
        .task(id: playlist.id) {
            count = try? await playlist.with([.tracks]).tracks?.count
        }
    }
}

/// The playlist opened: Play, Shuffle, and its songs.
struct AppleMusicPlaylistPage: View {
    let playlist: MusicKit.Playlist
    @State private var music = AppleMusicPlayback.shared
    @State private var tracks: [Track] = []
    @State private var loading = true
    @State private var problem: String?

    /// Only a playlist that is the person's own can be changed; Apple's and shared ones are view only, as is every playlist on the Apple TV and Mac.
    private var editable: Bool {
        #if os(iOS)
        switch playlist.kind {
        case .editorial?, .external?, .personalMix?, .replay?: false
        default: true
        }
        #else
        false
        #endif
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Button("Play", systemImage: "play.fill") { Task { await music.play(playlist, tracks: tracks) } }
                    Button("Shuffle", systemImage: "shuffle") { Task { await music.play(playlist, tracks: tracks, shuffled: true) } }
                }
                .buttonStyle(.bordered)
                .disabled(tracks.isEmpty)
            }
            Section {
                if loading {
                    ProgressView("Loading Songs…")
                } else if tracks.isEmpty {
                    Text("No songs in this playlist.").foregroundStyle(.secondary)
                }
                ForEach(tracks, id: \.id) { track in
                    Button { Task { await music.play(playlist, tracks: tracks, startingAt: track) } } label: {
                        VStack(alignment: .leading) {
                            Text(track.title)
                            Text(track.artistName).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                #if os(iOS)
                .onMove(perform: editable ? { from, to in tracks.move(fromOffsets: from, toOffset: to); save() } : nil)
                .onDelete(perform: editable ? { offsets in tracks.remove(atOffsets: offsets); save() } : nil)
                #endif
            } header: {
                Text(tracks.count == 1 ? "1 Song" : "\(tracks.count) Songs").font(.lyceumHeadline)
            }
        }
        .font(.lyceumBody)
        .navigationTitle(playlist.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if editable && !tracks.isEmpty { ToolbarItem(placement: .primaryAction) { EditButton() } } }
        #endif
        .alert("Playlist Not Changed", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
        .task { await load() }
    }

    private func load() async {
        tracks = Array((try? await playlist.with([.tracks]).tracks) ?? [])
        loading = false
    }

    /// Writes the new order, or the shorter list, back to Apple Music.
    private func save() {
        #if os(iOS)
        let kept = tracks
        Task {
            do {
                _ = try await MusicLibrary.shared.edit(playlist, items: kept)
            } catch {
                problem = "Apple Music did not accept the change, so the playlist is as it was."
                await load()
            }
        }
        #endif
    }
}

