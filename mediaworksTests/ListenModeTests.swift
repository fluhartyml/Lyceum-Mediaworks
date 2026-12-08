//
//  ListenModeTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct ListenModeTests {
    private let song = CachedFile(name: "s.mp3", kind: "audio"), video = CachedFile(name: "v.mp4", kind: "video")

    @Test func automaticFollowsTheFile() {
        #expect(ListenMode.automatic.isListening(to: song) && !ListenMode.automatic.isListening(to: video) && !ListenMode.automatic.isListening(to: nil))
        #expect(ListenMode.on.isListening(to: video) && !ListenMode.off.isListening(to: song))
    }

    @Test func podcastsAreKnown() {
        var tagged = CachedFile(name: "t.mp3", kind: "audio")
        tagged.info = CachedInfo()
        tagged.info?.mediaKind = "Podcast"
        var library = LibrarySnapshot(made: .now, macName: "Test", root: CachedFolder(name: "L", files: [song, video, tagged, CachedFile(name: "e.mp3", kind: "audio")]), playlists: [:])
        library.subscriptions = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 08", paths: ["e.mp3", "v.mp4"])], canRefresh: true)
        #expect(library.isPodcast("e.mp3") && library.isPodcast("t.mp3"))
        #expect(!library.isPodcast("s.mp3") && !library.isPodcast("v.mp4") && !library.isPodcast("gone.mp3"))
    }
}
