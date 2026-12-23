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

    // REM  LINE 056b: what plays on after a Top Shelf / Continue Watching title stays in its own group.
    private func video(_ name: String, show: String? = nil, episode: Int = 0, kind: String? = nil, checked: Bool = true) -> CachedFile {
        var file = CachedFile(name: name, kind: "video")
        var info = CachedInfo()
        info.show = show; info.season = show == nil ? nil : 1; info.episode = episode > 0 ? episode : nil; info.mediaKind = kind
        file.info = info
        file.checked = checked
        return file
    }

    /// Daily subscriptions, Music Videos, a show, and a folder of plain videos; a partly watched daily video and the music
    /// videos' playlist card are both on Continue Watching.
    private var groups: LibrarySnapshot {
        let daily = CachedFolder(name: "Daily", files: [video("d1.mp4"), video("d2.mp4"), video("d3.mp4")])
        let music = CachedFolder(name: "Music Videos", files: [video("m1.mp4", kind: "Music Video"), video("m2.mp4", kind: "Music Video"), video("m3.mp4", kind: "Music Video")])
        let show = CachedFolder(name: "Star Blazers", files: [video("e1.mp4", show: "Star Blazers", episode: 1), video("e2.mp4", show: "Star Blazers", episode: 2),
                                                              video("e3.mp4", show: "Star Blazers", episode: 3)])
        let plain = CachedFolder(name: "Home", files: [video("a.mp4"), video("b.mp4"), video("off.mp4", checked: false), video("c.mp4"),
                                                      CachedFile(name: "song.mp3", kind: "audio")])
        var s = LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", folders: [daily, music, show, plain]), playlists: nil)
        s.subscriptions = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 22", paths: ["Daily/d1.mp4", "Daily/d2.mp4", "Daily/d3.mp4"])], canRefresh: true)
        s.subscriptions?.oldestFirst = true
        return s
    }
    private var row: [ContinueCard] {
        [ContinueCard(path: "Daily/d2.mp4", sources: ["Daily/d2.mp4"]),
         ContinueCard(path: "Music Videos/m2.mp4", sources: ["Music Videos/m1.mp4", "Music Videos/m2.mp4"], queue: ["Music Videos/m2.mp4", "Music Videos/m3.mp4"])]
    }
    private func queue(_ path: String, newestFirst: Bool = false) -> [String] {
        ContinueWatching.queue(for: path, cards: row, in: groups, newestFirst: newestFirst)
    }

    @Test func aPartlyWatchedSubscriptionVideoGoesOnThroughItsDay() {
        #expect(queue("Daily/d2.mp4") == ["Daily/d1.mp4", "Daily/d2.mp4", "Daily/d3.mp4"])
        #expect(queue("Daily/d2.mp4", newestFirst: true) == ["Daily/d3.mp4", "Daily/d2.mp4", "Daily/d1.mp4"])
        // An unstarted New Today pick goes on through its day too.
        #expect(queue("Daily/d3.mp4", newestFirst: true) == ["Daily/d3.mp4", "Daily/d2.mp4", "Daily/d1.mp4"])
    }

    @Test func aPartlyWatchedEpisodeGoesOnThroughItsShow() {
        #expect(queue("Star Blazers/e2.mp4") == ["Star Blazers/e2.mp4", "Star Blazers/e3.mp4"])
    }

    @Test func aPartlyWatchedMusicVideoGoesOnThroughTheMusicVideos() {
        #expect(queue("Music Videos/m2.mp4") == ["Music Videos/m2.mp4", "Music Videos/m3.mp4"])
        #expect(queue("Music Videos/m1.mp4") == ["Music Videos/m1.mp4", "Music Videos/m2.mp4", "Music Videos/m3.mp4"])
    }

    @Test func aPartlyWatchedFolderVideoGoesOnThroughItsOwnFolder() {
        #expect(queue("Home/a.mp4") == ["Home/a.mp4", "Home/b.mp4", "Home/c.mp4"])
        #expect(queue("Home/b.mp4") == ["Home/b.mp4", "Home/c.mp4"])
    }

    @Test func selectAndPlayOnTheTopShelfAreToldApart() {
        let select = TopShelfFeed.path(from: URL(string: "mediaworks://open?path=Daily/d2.mp4")!)
        let play = TopShelfFeed.path(from: URL(string: "mediaworks://open?path=Daily/d2.mp4&play=1")!)
        #expect(select?.path == "Daily/d2.mp4" && select?.play == false)
        #expect(play?.path == "Daily/d2.mp4" && play?.play == true)
        #expect(ContinueWatching.folder(of: "Star Blazers/e2.mp4") == "Star Blazers" && ContinueWatching.folder(of: "top.mp4") == "")
    }
}
