//
//  PodcastTests.swift
//  mediaworksTests
//
//  Podcasts in Subscriptions (Podcasts.swift), on made-up feeds and a made-up folder. Nothing here uses the network.
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct PodcastTests {
    private let feed = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
    <title>Test &amp; Show</title><image><title>Not This</title></image>
    <item><title><![CDATA[Third: "Q&A"]]></title><itunes:title>Other</itunes:title><guid>c</guid><pubDate>Tue, 08 Dec 2026 06:00:00 -0600</pubDate>
    <enclosure url="http://example.com/c.mp3?x=1&amp;y=2" type="audio/mpeg" length="3"/></item>
    <item><title>No media</title><guid>n</guid></item>
    <item><title>Second</title><pubDate>Mon, 07 Dec 2026 06:00:00 GMT</pubDate><enclosure url="https://example.com/play" type="audio/x-m4a"/></item>
    <item><title>First</title><guid>a</guid><pubDate>Sun, 06 Dec 2026 06:00:00 +0000</pubDate><enclosure url="https://example.com/a" type="video/mp4"/></item>
    </channel></rss>
    """

    @Test func aFeedIsRead() throws {
        let read = try #require(PodcastFeedReader.read(Data(feed.utf8)))
        #expect(read.title == "Test & Show")
        #expect(read.episodes.map(\.title) == ["Third: \"Q&A\"", "Second", "First"])
        #expect(read.episodes.map(\.id) == ["c", "https://example.com/play", "a"])
        #expect(read.episodes.map(\.fileExtension) == ["mp3", "m4a", "mp4"])
        #expect(read.episodes[0].media.absoluteString == "https://example.com/c.mp3?x=1&y=2")
        #expect(read.episodes.allSatisfy { $0.published != nil })
        #expect(PodcastFeedReader.read(Data("<html><title>No</title></html>".utf8)) == nil)
        #expect(PodcastFeedReader.read(Data("not a feed".utf8)) == nil)
    }

    @Test func onlyWebAddresses() {
        #expect(PodcastShow.secure(URL(string: "feed://example.com/a")!)?.absoluteString == "https://example.com/a")
        #expect(PodcastShow.secure(URL(string: "file:///etc/hosts")!) == nil)
    }

    @Test func searchAnswersAreRead() throws {
        let data = Data(#"{"resultCount":3,"results":[{"collectionName":"A","artistName":"B","feedUrl":"http://example.com/f"},{"collectionName":"No feed"},{"collectionName":"A again","feedUrl":"https://example.com/f"}]}"#.utf8)
        #expect(try PodcastSearch.shows(in: data) == [PodcastShow(title: "A", author: "B", feed: URL(string: "https://example.com/f")!)])
    }

    @Test func episodesJoinTheDaysVideos() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "pods-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: root) }
        let folder = root.appending(path: "New", directoryHint: .isDirectory)
        for sub in ["Playlists", "2026 12 08"] { try files.createDirectory(at: folder.appending(path: sub), withIntermediateDirectories: true) }
        try "x".write(to: folder.appending(path: "2026 12 08/Z - Video.mp4"), atomically: true, encoding: .utf8)
        try "../2026 12 08/Z - Video.mp4\n".write(to: folder.appending(path: "Playlists/2026 12 08.m3u"), atomically: true, encoding: .utf8)
        let day = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        let episode = PodcastEpisode(id: "1", title: "What? A/B: #1", media: URL(string: "https://example.com/1.mp3")!)
        for n in 0..<2 {
            let download = root.appending(path: "download\(n)")
            try "sound".write(to: download, atomically: true, encoding: .utf8)
            try PodcastFolder.keep(download, show: "Show", episode: episode, in: folder, on: day)
        }
        #expect(SubscriptionFolder.days(in: folder, library: root) == [SubscriptionDay(name: "2026 12 08", paths: [
            "New/2026 12 08/Z - Video.mp4", "New/2026 12 08/Show - What A B #1.mp3", "New/2026 12 08/Show - What A B #1 2.mp3"])])
        #expect(try files.contentsOfDirectory(atPath: folder.appending(path: "2026 12 08").path).count == 3)
        #expect(PodcastFolder.fileName(show: "..S", episode: String(repeating: "é", count: 300)).utf8.count <= 200)
    }

    @Test func addingAndRemovingShowAtOnce() throws {
        let show = PodcastShow(title: "A", feed: URL(string: "https://example.com/f")!)
        var before = LibrarySnapshot(made: .now, macName: "Test", root: CachedFolder(name: "L"), playlists: [:])
        before.subscriptions = SubscriptionFeed(days: [], canRefresh: false, podcasts: [])
        let data = try JSONEncoder().encode(show)
        let added = before.applying(CacheRequest(op: .addPodcast, picture: data)).applying(CacheRequest(op: .addPodcast, picture: data))
        #expect(added.subscriptions?.podcasts == [show])
        #expect(added.applying(CacheRequest(op: .removePodcast, picture: data)).subscriptions?.podcasts == [])
    }

    @Test func theNewestFirstThenOnlyNewOnes() throws {
        let episodes = try #require(PodcastFeedReader.read(Data(feed.utf8))).episodes
        #expect(PodcastFolder.wanted(episodes, seen: [], isNew: true).map(\.id) == ["c"])
        #expect(PodcastFolder.wanted(episodes, seen: ["c"], isNew: true).isEmpty)
        #expect(PodcastFolder.wanted(episodes, seen: ["a"], isNew: false).map(\.id) == ["https://example.com/play", "c"])
        #expect(PodcastFolder.wanted(episodes + episodes, seen: [], isNew: false).count == 3)
    }
}
