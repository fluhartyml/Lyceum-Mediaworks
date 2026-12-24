//
//  LocalRemoteTests.swift
//  mediaworksTests
//

// REM  TMW.003 / TMW.005 (MediaWorks half): the remote status carries the title and album art, and older answers still read.

import Testing
import Foundation
@testable import mediaworks

struct LocalRemoteTests {
    @Test func statusCarriesTitleAndArt() throws {
        var state = RemoteState(tvName: "HomeLAB B", path: "Music/Song.m4a", isPlaying: true)
        state.title = "Song"
        state.artist = "Singer"
        state.album = "Record"
        state.artwork = Data([0x89, 0x50, 0x4E, 0x47])
        state.audio = true
        let back = try JSONDecoder().decode(RemoteState.self, from: JSONEncoder().encode(state))
        #expect(back == state)
        #expect(back.title == "Song")
        #expect(back.artwork == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(back.activePlayback)
    }

    @Test func olderStatusStillReads() throws {
        let old = try JSONDecoder().decode(RemoteState.self, from: Data(#"{"tvName":"Den","path":"A.mp4","isPlaying":false}"#.utf8))
        #expect(old.title == nil)
        #expect(old.artwork == nil)
        #expect(!old.activePlayback)
        // Open but nothing playing, or stopped: never the active player.
        #expect(!RemoteState(tvName: "Mac", path: nil, isPlaying: true).activePlayback)
        #expect(!RemoteState(tvName: "Mac", path: "A.mp4", isPlaying: false).activePlayback)
    }
}
