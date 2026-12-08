//
//  LibrarySearchTests.swift
//  mediaworksTests
//

#if !os(tvOS)
import Testing
import Foundation
import CoreSpotlight
@testable import mediaworks

struct LibrarySearchTests {
    private func library(title: String = "Bohemian Rhapsody") -> LibrarySnapshot {
        var song = CachedFile(name: "q.m4a", kind: "audio"), off = CachedFile(name: "off.mp4", kind: "video")
        song.info = CachedInfo(); song.info?.title = title; song.info?.artist = "Queen"; song.info?.album = "A Night at the Opera"
        off.checked = false
        let rock = CachedFolder(name: "Rock", files: [song, CachedFile(name: "Clip.mp4", kind: "video"), CachedFile(name: "cover.jpg", kind: "other"), off])
        return LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", folders: [CachedFolder(name: "Music", folders: [rock])]), playlists: nil)
    }

    @Test func checkedMediaWithTheirTags() {
        let all = SearchEntry.all(in: library())
        #expect(all.map(\.path) == ["Music/Rock/q.m4a", "Music/Rock/Clip.mp4"])
        #expect(all.map(\.title) == ["Bohemian Rhapsody", "Clip"] && all.map(\.detail) == ["Queen · A Night at the Opera", "Rock"])
    }

    @Test func onlyWhatChangedIsSent() {
        let first = SearchEntry.all(in: library())
        var sent = Dictionary(uniqueKeysWithValues: first.map { ($0.path, $0.mark) })
        #expect(SearchEntry.changes(first, since: sent).add.isEmpty && SearchEntry.changes(first, since: sent).remove.isEmpty)
        sent["gone.mp4"] = "x"
        let next = SearchEntry.changes(SearchEntry.all(in: library(title: "Bo Rhap")), since: sent)
        #expect(next.add.map(\.title) == ["Bo Rhap"] && next.remove == ["gone.mp4"])
    }

    @Test func aPickGivesItsPath() {
        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: "Music/Rock/q.m4a"]
        #expect(LibrarySearch.path(from: activity) == "Music/Rock/q.m4a")
        #expect(LibrarySearch.path(from: NSUserActivity(activityType: "other")) == nil)
    }
}
#endif
