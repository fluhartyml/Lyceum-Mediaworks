//
//  WatchMarkTests.swift
//  mediaworksTests
//
//  New, partway and watched (WatchMarks.swift), on settings of their own. Nothing here reaches iCloud.
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct WatchMarkTests {
    private func settings() -> UserDefaults { UserDefaults(suiteName: "watch-\(UUID().uuidString)")! }

    @Test func marksAreKeptAndCounted() {
        let defaults = settings()
        let marks = PlayedMarks(defaults: defaults, sends: false)
        #expect(marks.unwatched(["a", "b"]) == 2 && marks.state("a", length: 100) == .new)
        marks.add("a")
        marks.add("/outside/the/library.mp4")
        #expect(marks.unwatched(["a", "b"]) == 1 && marks.state("a", length: 100) == .watched)
        #expect(!marks.has("/outside/the/library.mp4"))
        #expect(PlayedMarks(defaults: defaults, sends: false).has("a"))
        marks.set("a", watched: false)
        #expect(!PlayedMarks(defaults: defaults, sends: false).has("a"))
    }

    @Test func theNewerChangeWins() {
        let marks = PlayedMarks(defaults: settings(), sends: false)
        let now = Date.now
        marks.set("a", watched: false, at: now)
        #expect(!marks.adopt("a", .init(watched: true, when: now.addingTimeInterval(-60))) && !marks.has("a"))
        #expect(marks.adopt("a", .init(watched: true, when: now.addingTimeInterval(60))) && marks.has("a"))
    }

    @Test func playedFromOlderBuildsIsKept() {
        let defaults = settings()
        defaults.set(["old": Date.now], forKey: "playedToEnd")
        #expect(PlayedMarks(defaults: defaults, sends: false).has("old"))
    }

    @Test func timeLeftIsInWords() {
        #expect(timeLeft(720).hasSuffix("left") && timeLeft(720).contains("12"))
        #expect(timeLeft(5).contains("1"))
        #expect(timeLeft(3900).contains("1") && timeLeft(3900).contains("5"))
    }
}
