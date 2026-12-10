//
//  RemoveWatchedTests.swift
//  mediaworksTests
//
// REM  Line 047 (RemoveWatched.swift): a watched video goes only once its days have passed since it was marked watched, only from
// REM  the Subscriptions folder, and never one that is unwatched or moved away.

import Testing
import Foundation
@testable import mediaworks

struct RemoveWatchedTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func daysAgo(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }

    @Test func theClockStartsWhenItWasMarkedWatched() {
        #expect(!RemoveWatched.day.isOver(watchedAt: daysAgo(0.9), now: now) && RemoveWatched.day.isOver(watchedAt: daysAgo(1), now: now))
        #expect(!RemoveWatched.week.isOver(watchedAt: daysAgo(6.9), now: now) && RemoveWatched.week.isOver(watchedAt: daysAgo(7), now: now))
        #expect(!RemoveWatched.month.isOver(watchedAt: daysAgo(29.9), now: now) && RemoveWatched.month.isOver(watchedAt: daysAgo(30), now: now))
        #expect(!RemoveWatched.never.isOver(watchedAt: daysAgo(10_000), now: now))
        #expect(RemoveWatched.current(UserDefaults(suiteName: "rw-\(UUID())")!) == .never)
    }

    @Test func onlyWatchedLongEnoughAndStillInTheFolderGo() throws {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appending(path: "RW-\(UUID().uuidString)", directoryHint: .isDirectory).standardizedFileURL
        defer { try? fm.removeItem(at: library) }
        func put(_ path: String, _ text: String = "x") throws {
            let url = library.appending(path: path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        for p in ["Subs/2026 12 01/old.mp4", "Subs/2026 12 01/recent.mp4", "Subs/2026 12 01/unwatched.mp4", "Movies/listed.mp4"] { try put(p) }
        try put("Subs/Playlists/2026 12 01.m3u", "#EXTM3U\n../2026 12 01/old.mp4\n../2026 12 01/recent.mp4\n../2026 12 01/unwatched.mp4\n../../Movies/listed.mp4\n")
        let subs = library.appending(path: "Subs")
        let watched = ["Subs/2026 12 01/old.mp4": daysAgo(8), "Subs/2026 12 01/recent.mp4": daysAgo(2), "Movies/listed.mp4": daysAgo(40)]

        #expect(SubscriptionFolder.watchedToRemove(in: subs, library: library, watched: watched, rule: .never, now: now).isEmpty)
        #expect(SubscriptionFolder.watchedToRemove(in: subs, library: library, watched: watched, rule: .week, now: now).map(\.lastPathComponent) == ["old.mp4"])
        #expect(Set(SubscriptionFolder.watchedToRemove(in: subs, library: library, watched: watched, rule: .day, now: now).map(\.lastPathComponent))
                == ["old.mp4", "recent.mp4"])
        #expect(SubscriptionFolder.watchedToRemove(in: subs, library: library, watched: watched, rule: .month, now: now).isEmpty)
    }

    @MainActor
    @Test func onlyMarksThatStillSayWatchedCount() {
        let marks = PlayedMarks(defaults: UserDefaults(suiteName: "rw-\(UUID())")!, sends: false)
        marks.set("a.mp4", watched: true, at: daysAgo(3))
        marks.set("b.mp4", watched: true, at: daysAgo(3))
        marks.set("b.mp4", watched: false, at: daysAgo(1))
        #expect(marks.watchedTimes(["a.mp4", "b.mp4", "c.mp4"]) == ["a.mp4": daysAgo(3)])
    }
}
