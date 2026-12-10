//
//  FolderTrashTests.swift
//  mediaworksTests
//
//  Line 052: a folder moved to the Trash from iPhone, iPad or Apple TV leaves the listing at once, with what was inside it.
//

import Testing
import Foundation
@testable import mediaworks

struct FolderTrashTests {
    private func library() -> LibrarySnapshot {
        let lab = CachedFolder(name: "HomeLab", folders: [CachedFolder(name: "Pi", files: [CachedFile(name: "p.mp4", kind: "video")])],
                               files: [CachedFile(name: "h.mp4", kind: "video")])
        var snap = LibrarySnapshot(made: .now, macName: "HomeLAB B",
                                   root: CachedFolder(name: "", folders: [lab, CachedFolder(name: "Movies", files: [CachedFile(name: "m.mp4", kind: "video")])]))
        snap.subscriptions = SubscriptionFeed(days: [SubscriptionDay(name: "2026 12 10", paths: ["HomeLab/Pi/p.mp4"]),
                                                     SubscriptionDay(name: "2026 12 09", paths: ["Movies/m.mp4", "HomeLab/h.mp4"])], canRefresh: true)
        return snap
    }

    @Test func aFolderLeavesWithEverythingInIt() {
        let after = library().applying(CacheRequest(op: .trash, path: "HomeLab"))
        #expect(after.root.folders.map(\.name) == ["Movies"])
        #expect(after.subscriptions?.days.map(\.name) == ["2026 12 09"])
        #expect(after.subscriptions?.days.first?.paths == ["Movies/m.mp4"])
    }

    @Test func aFolderInsideLeavesAlone() {
        let after = library().applying(CacheRequest(op: .trash, path: "HomeLab/Pi"))
        #expect(after.folder(at: "HomeLab/Pi") == nil)
        #expect(after.file(at: "HomeLab/h.mp4") != nil)
    }

    @Test func aFileStillLeavesAsBefore() {
        let after = library().applying(CacheRequest(op: .trash, path: "HomeLab/h.mp4"))
        #expect(after.file(at: "HomeLab/h.mp4") == nil)
        #expect(after.folder(at: "HomeLab/Pi") != nil)
    }
}
