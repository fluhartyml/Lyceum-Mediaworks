import Testing
import Foundation
@testable import mediaworks

// Settings → Advanced: Uncheck After Playing, and Thumbs Up When Played 100% (Dec 24, 2026).
struct PlaybackTogglesTests {
    @Test func videoCountsAsFinishedInItsCredits() {
        // A 1-hour video: credits begin 144 s before the end (4%).
        #expect(PlaybackToggles.finished(path: "Movies/Film.mp4", seconds: 3600 - 150, duration: 3600))
        #expect(!PlaybackToggles.finished(path: "Movies/Film.mp4", seconds: 1800, duration: 3600))
    }

    @Test func songCountsAsFinishedOnlyNearItsEnd() {
        #expect(PlaybackToggles.finished(path: "Music/Song.mp3", seconds: 195, duration: 200))
        #expect(!PlaybackToggles.finished(path: "Music/Song.mp3", seconds: 150, duration: 200))
        #expect(!PlaybackToggles.finished(path: "Music/Song.mp3", seconds: 0, duration: 0))
    }

    @Test func autoThumbsUpLeavesExistingRatingsAlone() {
        #expect(PlaybackToggles.thumbsUpChanges(rating: .init(up: true, down: false), uncheckAgain: false).isEmpty)
        #expect(PlaybackToggles.thumbsUpChanges(rating: .init(up: false, down: true), uncheckAgain: true).isEmpty)
        #expect(PlaybackToggles.thumbsUpChanges(rating: .init(up: false, down: false), uncheckAgain: false) == [.thumbsUp])
    }

    @Test func autoThumbsUpKeepsAFileUncheckAfterPlayingTookOut() {
        #expect(PlaybackToggles.thumbsUpChanges(rating: .init(up: false, down: false), uncheckAgain: true) == [.thumbsUp, .uncheck])
    }

    @Test func bothTogglesAreOffByDefault() {
        #expect(UserDefaults.standard.object(forKey: "uncheckAfterPlaying-never-set") == nil)
        #expect(!UserDefaults(suiteName: "playbackTogglesTest")!.bool(forKey: PlaybackToggles.uncheckKey))
        #expect(!UserDefaults(suiteName: "playbackTogglesTest")!.bool(forKey: PlaybackToggles.thumbsUpKey))
    }
}
