//
//  KeepSubscriptionsTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

struct KeepSubscriptionsTests {
    private func date(_ d: Int, _ h: Int = 0, month: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: month, day: d, hour: h))! }

    @Test func aDayStaysForTheWholeTimeAfterItEnds() {
        #expect(!KeepSubscriptions.day.isOver(date(7), now: date(8, 23)) && KeepSubscriptions.day.isOver(date(7), now: date(9)))
        #expect(!KeepSubscriptions.week.isOver(date(1), now: date(8, 23)) && KeepSubscriptions.week.isOver(date(1), now: date(9)))
        #expect(!KeepSubscriptions.month.isOver(date(7, month: 11), now: date(7, 23)) && KeepSubscriptions.month.isOver(date(7, month: 11), now: date(8)))
        #expect(!KeepSubscriptions.forever.isOver(date(1, month: 1), now: date(31)))
    }

    /// A real folder: an old day, a new day, a file moved away, a file nobody listed, and a list that is not a date.
    @Test func onlyExpiredListedFilesStillInTheFolderGo() throws {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appending(path: "Keep-\(UUID().uuidString)", directoryHint: .isDirectory).standardizedFileURL
        defer { try? fm.removeItem(at: library) }
        let subs = library.appending(path: "Subs"), lists = subs.appending(path: "Playlists")
        func put(_ path: String, _ text: String = "x") throws {
            let url = library.appending(path: path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        for p in ["Subs/2026 12 01/old.mp4", "Subs/2026 12 01/both.mp4", "Subs/2026 12 01/pod.mp3", "Subs/2026 12 08/new.mp4", "Subs/2026 11 30/unlisted.mp4",
                  "Subs/2026 11 29/gone.mp4", "Movies/moved.mp4", "Movies/listed.mp4", "Subs/Mix/mix.mp4"] { try put(p) }
        try put("Subs/Playlists/2026 12 01.m3u", "#EXTM3U\n../2026 12 01/old.mp4\n../2026 12 01/both.mp4\n../2026 12 01/moved.mp4\n../../Movies/listed.mp4\n")
        try put("Subs/Playlists/2026 12 01 Podcasts.m3u", "../2026 12 01/pod.mp3\n")
        try put("Subs/Playlists/2026 11 29.m3u", "../2026 11 29/gone.mp4\n")
        try put("Subs/Playlists/2026 12 08.m3u", "../2026 12 08/new.mp4\n../2026 12 01/both.mp4\n")
        try put("Subs/Playlists/Mix.m3u", "../Mix/mix.mp4\n")

        #expect(SubscriptionFolder.expired(in: subs, library: library, keep: .forever, now: date(9)) == .init())
        let old = SubscriptionFolder.expired(in: subs, library: library, keep: .week, now: date(9))
        #expect(Set(old.files.map(\.lastPathComponent)) == ["old.mp4", "pod.mp3", "gone.mp4"])
        #expect(Set(old.lists.map(\.lastPathComponent)) == ["2026 12 01.m3u", "2026 12 01 Podcasts.m3u", "2026 11 29.m3u"])

        for url in old.files + old.lists { try fm.removeItem(at: url) }
        old.folders.forEach(SubscriptionFolder.removeIfEmpty)
        func there(_ p: String) -> Bool { fm.fileExists(atPath: library.appending(path: p).path) }
        #expect(there("Subs/2026 12 01/both.mp4") && there("Subs/2026 12 08/new.mp4") && there("Subs/2026 11 30/unlisted.mp4"))
        #expect(there("Movies/moved.mp4") && there("Movies/listed.mp4") && there("Subs/Mix/mix.mp4") && !there("Subs/2026 11 29"))
        #expect(Set(SubscriptionFolder.days(in: subs, library: library).map(\.name)) == ["2026 12 08", "Mix"])
        _ = lists
    }
}
