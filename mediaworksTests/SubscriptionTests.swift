//
//  SubscriptionTests.swift
//  mediaworksTests
//
//  The subscriptions folder (Subscriptions.swift), run on a made-up folder in the temporary directory.
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct SubscriptionTests {
    /// A library with a subscriptions folder in it.
    private func library() throws -> (root: URL, folder: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "subs-\(UUID().uuidString)", directoryHint: .isDirectory)
        let folder = root.appending(path: "New Videos", directoryHint: .isDirectory)
        for sub in ["Playlists", "Channel One", "Héllo, Y'all #2"] {
            try FileManager.default.createDirectory(at: folder.appending(path: sub), withIntermediateDirectories: true)
        }
        return (root, folder)
    }

    private func write(_ text: String, _ folder: URL, _ path: String) throws {
        try text.write(to: folder.appending(path: path), atomically: true, encoding: .utf8)
    }

    @Test func daysAreNewestFirstAndKeepTheirOrder() throws {
        let (root, folder) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        for f in ["Channel One/b.mp4", "Channel One/a.mp4", "Héllo, Y'all #2/50% off? (yes).mp4"] { try write("x", folder, f) }
        try write("#EXTM3U\n#EXTINF:-1,B\n../Channel One/b.mp4\n#EXTINF:-1,A\n../Channel One/a.mp4\n", folder, "Playlists/2026 12 07.m3u")
        try write("#EXTM3U\r\n../Héllo, Y'all #2/50% off? (yes).mp4\r\n", folder, "Playlists/2027 01 02.m3u")
        try write("../Channel One/a.mp4\n", folder, "Playlists/Favorites.m3u8")
        let days = SubscriptionFolder.days(in: folder, library: root)
        #expect(days.map(\.name) == ["2027 01 02", "2026 12 07", "Favorites"])
        #expect(days[0].paths == ["New Videos/Héllo, Y'all #2/50% off? (yes).mp4"])
        // The list is written newest first; a day runs oldest first.
        #expect(days[1].paths == ["New Videos/Channel One/a.mp4", "New Videos/Channel One/b.mp4"])
    }

    @Test func publishedTimesDecideWhenEveryFileHasOne() throws {
        let (root, folder) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        for f in ["a.mp4", "b.mp4", "pod.mp3"] { try write("x", folder, "Channel One/\(f)") }
        let pod = "#EXTM3U\n#PUBLISHED:2026-12-08T10:00:00Z\n../Channel One/pod.mp3\n"
        try write(pod, folder, "Playlists/2026 12 08 Podcasts.m3u")
        try write("#PUBLISHED:2026-12-08T11:00:00Z\n#EXTINF:-1,B\n../Channel One/b.mp4\n#PUBLISHED:2026-12-08T09:00:00Z\n../Channel One/a.mp4\n", folder, "Playlists/2026 12 08.m3u")
        func names() -> [String]? { SubscriptionFolder.days(in: folder, library: root).first?.paths.map { ($0 as NSString).lastPathComponent } }
        #expect(names() == ["a.mp4", "pod.mp3", "b.mp4"])
        // One file without a time: the lists' own order, podcasts after the videos.
        try write("../Channel One/b.mp4\n#PUBLISHED:2026-12-08T09:00:00Z\n../Channel One/a.mp4\n", folder, "Playlists/2026 12 08.m3u")
        #expect(names() == ["a.mp4", "b.mp4", "pod.mp3"])
    }

    @Test func theSortMenuTurnsADayRound() {
        let day = SubscriptionDay(name: "2026 12 08", paths: ["1", "2"]), list = SubscriptionDay(name: "Favorites", paths: ["1", "2"])
        let new = SubscriptionFeed(days: [day], canRefresh: true, oldestFirst: true), old = SubscriptionFeed(days: [day], canRefresh: true)
        #expect(new.paths(day, newestFirst: false) == ["1", "2"] && new.paths(day, newestFirst: true) == ["2", "1"])
        #expect(old.paths(day, newestFirst: false) == ["2", "1"] && old.paths(day, newestFirst: true) == ["1", "2"])
        #expect(new.paths(list, newestFirst: true) == ["1", "2"])
    }

    /// One folder per day, named like its playlist (the layout since 2026-12-07).
    @Test func dayFoldersWork() throws {
        let (root, folder) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: folder.appending(path: "2026 12 07"), withIntermediateDirectories: true)
        try write("x", folder, "2026 12 07/Channel One - First.mp4")
        try write("#EXTM3U\n../2026 12 07/Channel One - First.mp4\n", folder, "Playlists/2026 12 07.m3u")
        #expect(SubscriptionFolder.days(in: folder, library: root)
                == [SubscriptionDay(name: "2026 12 07", paths: ["New Videos/2026 12 07/Channel One - First.mp4"])])
    }

    @Test func missingRepeatedAndOutsideFilesAreLeftOut() throws {
        let (root, folder) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("x", folder, "Channel One/a.mp4")
        try write("../Channel One/gone.mp4\n../Channel One/a.mp4\n../Channel One/a.mp4\n../../../outside.mp4\n/etc/hosts\n", folder, "Playlists/2026 12 07.m3u")
        try write("../Channel One/gone.mp4\n", folder, "Playlists/2026 12 06.m3u")
        let days = SubscriptionFolder.days(in: folder, library: root)
        #expect(days == [SubscriptionDay(name: "2026 12 07", paths: ["New Videos/Channel One/a.mp4"])])
    }

    @Test func onlyRealDatesAreDates() {
        #expect(SubscriptionDay(name: "2026 12 07", paths: []).date != nil)
        #expect(SubscriptionDay(name: "2026 13 40", paths: []).date == nil)
        #expect(SubscriptionDay(name: "Favorites", paths: []).title == "Favorites")
    }

    @Test func refreshLeavesOneRequestAndTheStatusShowsItsEnd() throws {
        let (root, folder) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!SubscriptionFolder.canRefresh(folder))
        #expect(throws: (any Error).self) { try SubscriptionFolder.ask(folder) }
        let requests = folder.appending(path: ".refresh-requests")
        try FileManager.default.createDirectory(at: requests, withIntermediateDirectories: true)
        #expect(SubscriptionFolder.canRefresh(folder))
        #expect(!SubscriptionFolder.isAsked(folder))
        let before = SubscriptionFolder.status(in: folder)
        #expect(before.line == nil)
        try SubscriptionFolder.ask(folder)
        #expect(SubscriptionFolder.isAsked(folder))
        #expect(try FileManager.default.contentsOfDirectory(atPath: requests.path).count == 1)
        try write("2026-12-07 15:40 CT - done - 3 new\n", folder, ".refresh-status")
        let after = SubscriptionFolder.status(in: folder)
        #expect(after != before)
        #expect(after.line == "2026-12-07 15:40 CT - done - 3 new")
    }

    private func snapshot(_ feed: SubscriptionFeed?) -> LibrarySnapshot {
        var s = LibrarySnapshot(made: .now, macName: "Test", root: CachedFolder(name: "Library"), playlists: ["Mix": ["V/a.mp4"]])
        s.root.folders = [CachedFolder(name: "V", files: ["a.mp4", "b.mp4"].map { CachedFile(name: $0, kind: "video") })]
        s.subscriptions = feed
        return s
    }

    @Test func theResultIsSaidPlainly() {
        func said(_ status: String?) -> String? { SubscriptionFeed(days: [], status: status, canRefresh: true).result }
        #expect(said("2026-12-07 16:24 CT - done - 2 new")?.hasPrefix("2 new videos. Checked ") == true)
        #expect(said("2026-12-07 16:24 CT - done - 1 new")?.hasPrefix("1 new video. Checked ") == true)
        #expect(said("2026-12-07 16:24 CT - done - 0 new")?.hasPrefix("No new videos. Checked ") == true)
        #expect(said("2026-12-07 16:24 CT - problem (see ~/Library/Logs/yt-subs.log) - 3 new")?
            .hasPrefix("The last check had a problem. 3 new videos. Checked ") == true)
        #expect(said("something else") == "Last check: something else")
        #expect(said(nil) == nil && said("") == nil)
    }

    @Test func deleteAndRefreshShowAtOnce() {
        let feed = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 07", paths: ["V/a.mp4", "V/b.mp4"]),
                                           SubscriptionDay(name: "2026 12 06", paths: ["V/a.mp4"])], canRefresh: true, problem: "old")
        let deleted = snapshot(feed).applying(CacheRequest(op: .trash, path: "V/a.mp4"))
        #expect(deleted.subscriptions?.days == [SubscriptionDay(name: "2026 12 07", paths: ["V/b.mp4"])])
        #expect(deleted.file(at: "V/a.mp4") == nil && deleted.file(at: "V/b.mp4") != nil)
        let asked = snapshot(feed).applying(CacheRequest(op: .refreshSubscriptions))
        #expect(asked.subscriptions?.refreshing != nil && asked.subscriptions?.problem == nil)
    }

    @Test func movingAVideoKeepsItAndTakesItOffItsDay() {
        let feed = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 07", paths: ["V/a.mp4", "V/b.mp4"])], canRefresh: true)
        var before = snapshot(feed)
        before.root.folders.append(CachedFolder(name: "Keep", folders: [CachedFolder(name: "Funny", files: [CachedFile(name: "B.mp4", kind: "video")])]))
        #expect(MoveToFolderSheet.choices(in: before.root, for: ["V/a.mp4"]).map(\.path) == ["Keep", "Keep/Funny"])
        // Files from two folders can go to either one (line 032).
        #expect(MoveToFolderSheet.choices(in: before.root, for: ["V/a.mp4", "Keep/Funny/B.mp4"]).map(\.path).contains("V"))
        // Line 033: the tree has the same folders; a file's own folder can't be picked, and shows only if it holds others.
        let tree = MoveToFolderSheet.tree(in: before.root, for: ["V/a.mp4"])
        #expect(tree.map(\.path) == ["Keep"] && tree.first?.children?.map(\.path) == ["Keep/Funny"])
        before.root.folders[1].files = [CachedFile(name: "c.mp4", kind: "video")]
        #expect(MoveToFolderSheet.tree(in: before.root, for: ["Keep/c.mp4"]).first { $0.path == "Keep" }?.canPick == false)
        #expect(MoveToFolderSheet.isTaken("b.mp4", in: "Keep/Funny", of: before.root))
        #expect(!MoveToFolderSheet.isTaken("a.mp4", in: "Keep/Funny", of: before.root))
        let after = before.applying(CacheRequest(op: .moveItem, path: "V/a.mp4", newName: "Keep/Funny"))
        #expect(after.file(at: "V/a.mp4") == nil && after.file(at: "Keep/Funny/a.mp4") != nil)
        #expect(after.subscriptions?.days == [SubscriptionDay(name: "2026 12 07", paths: ["V/b.mp4"])])
    }

    /// Line 031: the Mac's reason when it gives one; from an older Mac, a file still in its place is the only sign.
    @Test func aFailedDeleteIsNoticed() {
        var request = CacheRequest(op: .trash, path: "V/a.mp4")
        request.id = "1"
        var answer = snapshot(nil)
        answer.serverBuild = "341 · test"
        #expect(answer.refusal(of: request) == nil)
        answer.refusals = ["1": "No permission"]
        #expect(answer.refusal(of: request) == "No permission")
        answer.refusals = nil
        answer.serverBuild = "333 · test"
        #expect(answer.refusal(of: request) != nil)
        #expect(answer.applying(request).refusal(of: request) == nil)
    }

    /// A listing from a Mac that never heard of subscriptions still opens, and a new one survives the trip.
    @Test func listingsTravelBothWays() throws {
        let old = try LibraryCache.encoder.encode(snapshot(nil))
        #expect(!String(decoding: old, as: UTF8.self).contains("subscriptions"))
        #expect(try LibraryCache.decoder.decode(LibrarySnapshot.self, from: old).subscriptions == nil)
        let feed = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 07", paths: ["V/a.mp4"])], status: "done", canRefresh: true)
        let data = try LibraryCache.encoder.encode(snapshot(feed))
        #expect(try LibraryCache.decoder.decode(LibrarySnapshot.self, from: data).subscriptions == feed)
    }
}
