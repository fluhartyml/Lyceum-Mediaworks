//
//  TopShelfTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct TopShelfTests {
    private var noon: Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))! }
    private var library: LibrarySnapshot {
        var off = CachedFile(name: "off.mp4", kind: "video")
        off.checked = false
        let day = CachedFolder(name: "D", files: [CachedFile(name: "a.mp4", kind: "video"), CachedFile(name: "b.mp4", kind: "video"),
                                                  CachedFile(name: "p.mp3", kind: "audio"), off])
        var s = LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", folders: [day]), playlists: nil)
        s.subscriptions = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 08", paths: ["D/a.mp4", "D/p.mp3", "D/off.mp4", "D/b.mp4", "D/gone.mp4"])], canRefresh: true)
        s.subscriptions?.oldestFirst = true
        return s
    }

    @Test func onlyTodaysVideosNotStarted() {
        let all = TopShelfFeed.newToday(library, newestFirst: false, now: noon) { _ in true }
        #expect(all?.day == "2026 12 08" && all?.items.map(\.path) == ["D/a.mp4", "D/b.mp4"])
        #expect(TopShelfFeed.newToday(library, newestFirst: true, now: noon) { _ in true }?.items.map(\.path) == ["D/b.mp4", "D/a.mp4"])
        #expect(TopShelfFeed.newToday(library, newestFirst: false, now: noon) { $0 != "D/a.mp4" }?.items.map(\.path) == ["D/b.mp4"])
    }

    @Test func noRowWhenNothingIsNewOrTheDayIsOver() {
        #expect(TopShelfFeed.newToday(library, newestFirst: false, now: noon) { _ in false } == nil)
        #expect(TopShelfFeed.newToday(library, newestFirst: false, now: noon + 86400) { _ in true } == nil)
    }
}
