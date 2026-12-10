//
//  FolderShownTests.swift
//  mediaworksTests
//
//  Line 049: a folder turned off for the other devices stays in the Mac's listing and is left out on iPhone, iPad and Apple TV.
//

import Testing
import Foundation
@testable import mediaworks

struct FolderShownTests {
    private func file(_ n: String) -> CachedFile { CachedFile(name: n, kind: "video") }

    private func library(_ shown: [String: FolderShown]?) -> LibrarySnapshot {
        let lab = CachedFolder(name: "HomeLab", folders: [CachedFolder(name: "Pi", files: [file("p.mp4")])], files: [file("h.mp4")])
        let movies = CachedFolder(name: "Movies", files: [file("m.mp4")])
        var snap = LibrarySnapshot(made: .now, macName: "HomeLAB B", root: CachedFolder(name: "", folders: [lab, movies]),
                                   playlists: ["Watchlist": ["HomeLab/h.mp4", "Movies/m.mp4", "HomeLab/Pi/p.mp4"]])
        snap.subscriptions = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 10", paths: ["HomeLab/h.mp4"]),
                                                     SubscriptionDay(name: "2026 12 09", paths: ["Movies/m.mp4"])], canRefresh: true)
        snap.shown = shown
        return snap
    }

    @Test func onByDefaultEverythingShows() {
        let snap = library(nil).forOtherDevices()
        #expect(snap.root.folders.map(\.name) == ["HomeLab", "Movies"])
        #expect(snap.playlists?["Watchlist"]?.count == 3)
    }

    @Test func aFolderTurnedOffLeavesWithEverythingInIt() {
        let snap = library(["HomeLab": FolderShown(shown: false, changed: .now)]).forOtherDevices()
        #expect(snap.root.folders.map(\.name) == ["Movies"])
        #expect(snap.playlists?["Watchlist"] == ["Movies/m.mp4"])
        #expect(snap.subscriptions?.days.map(\.name) == ["2026 12 09"])
    }

    @Test func aFolderInsideCanBeTurnedOffAlone() {
        let snap = library(["HomeLab/Pi": FolderShown(shown: false, changed: .now)]).forOtherDevices()
        #expect(snap.root.folders.first?.folders.isEmpty == true)
        #expect(snap.root.folders.first?.files.map(\.name) == ["h.mp4"])
        #expect(snap.playlists?["Watchlist"] == ["HomeLab/h.mp4", "Movies/m.mp4"])
    }

    @Test func theNewestChangeWinsAndATieTurnsItOff() {
        let early = Date(timeIntervalSince1970: 100), late = Date(timeIntervalSince1970: 200)
        let a = ["X": FolderShown(shown: false, changed: early)], b = ["X": FolderShown(shown: true, changed: late)]
        #expect(FolderVisibility.newest(a, b)["X"]?.shown == true)
        #expect(FolderVisibility.newest(b, a)["X"]?.shown == true)
        let tie = ["X": FolderShown(shown: true, changed: early)]
        #expect(FolderVisibility.newest(a, tie)["X"]?.shown == false)
        #expect(FolderVisibility.newest(tie, a)["X"]?.shown == false)
    }

    @Test func aRenamedFolderKeepsItsSetting() {
        let moved = FolderVisibility.folderMoved(["Lab": FolderShown(shown: false, changed: .now), "Lab/Pi": FolderShown(shown: false, changed: .now),
                                                  "Labs": FolderShown(shown: false, changed: .now)], from: "Lab", to: "HomeLab")
        #expect(Set(moved.keys) == ["HomeLab", "HomeLab/Pi", "Labs"])
    }
}
