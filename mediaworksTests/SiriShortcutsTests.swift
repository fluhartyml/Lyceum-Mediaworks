//
//  SiriShortcutsTests.swift
//  mediaworksTests
//
//  Line 026: what Siri and Shortcuts can find, and what each intent asks the player to play.
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
@Suite(.serialized)
struct SiriShortcutsTests {
    private static var library: LibrarySnapshot {
        let rock = CachedFolder(name: "Rock", files: [CachedFile(name: "Back in Black.m4a", kind: "audio"),
                                                      CachedFile(name: "cover.jpg", kind: "other")])
        let music = CachedFolder(name: "Music", folders: [rock])
        let movies = CachedFolder(name: "Movies", files: [CachedFile(name: "The Black Hole.mp4", kind: "video"),
                                                          CachedFile(name: "Tron.mp4", kind: "video")])
        return LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", folders: [music, movies]),
                               playlists: ["Road Trip": ["Movies/Tron.mp4", "Movies/gone.mp4", "Music/Rock/Back in Black.m4a"],
                                           "Empty": [], "Lost": ["Movies/gone.mp4"]])
    }

    init() { SiriLibrary.source = { Self.library }; SiriPick.shared.request = nil }

    @Test func everyMediaFileByItsPathAndNothingElse() {
        #expect(SiriLibrary.allMedia(Self.library).sorted() == ["Movies/The Black Hole.mp4", "Movies/Tron.mp4", "Music/Rock/Back in Black.m4a"])
        #expect(SiriLibrary.title("Music/Rock/Back in Black.m4a") == "Back in Black")
    }

    @Test func aSpokenNameFindsTitlesWithEveryWord() async throws {
        let black = try await MediaQuery().entities(matching: "black").map(\.id).sorted()
        #expect(black == ["Movies/The Black Hole.mp4", "Music/Rock/Back in Black.m4a"])
        #expect(try await MediaQuery().entities(matching: "black hole").map(\.id) == ["Movies/The Black Hole.mp4"])
        #expect(try await MediaQuery().entities(for: ["Movies/Tron.mp4", "Movies/gone.mp4"]).map(\.id) == ["Movies/Tron.mp4"])
    }

    @Test func playlistsOfferedAreTheOnesWithSomethingInThem() async throws {
        #expect(try await PlaylistQuery().suggestedEntities().map(\.id) == ["Lost", "Road Trip"])
        #expect(try await PlaylistQuery().entities(matching: "road").map(\.id) == ["Road Trip"])
    }

    @Test func playMediaAsksForThatFileAndItsFolder() async throws {
        let intent = PlayMediaIntent()
        intent.media = MediaEntity(id: "Movies/Tron.mp4")
        _ = try await intent.perform()
        #expect(SiriPick.shared.request?.path == "Movies/Tron.mp4")
        #expect(SiriPick.shared.request?.queue == [])
    }

    @Test func playPlaylistSkipsFilesThatAreGone() async throws {
        let intent = PlayPlaylistIntent()
        intent.playlist = PlaylistEntity(id: "Road Trip")
        _ = try await intent.perform()
        #expect(SiriPick.shared.request?.path == "Movies/Tron.mp4")
        #expect(SiriPick.shared.request?.queue == ["Movies/Tron.mp4", "Music/Rock/Back in Black.m4a"])
    }

    @Test func aPlaylistWithNothingLeftAsksAgainAndPlaysNothing() async {
        let intent = PlayPlaylistIntent()
        intent.playlist = PlaylistEntity(id: "Lost")
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        #expect(SiriPick.shared.request == nil)
    }
}
