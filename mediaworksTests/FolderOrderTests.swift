//
//  FolderOrderTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

struct FolderOrderTests {
    private func file(_ n: String) -> CachedFile { CachedFile(name: n, kind: "video") }
    private func order(_ names: [String], _ t: Double) -> FolderOrder { FolderOrder(names: names, changed: Date(timeIntervalSince1970: t)) }
    private var library: LibrarySnapshot {
        let rock = CachedFolder(name: "Rock", folders: [CachedFolder(name: "Live", files: [file("z")])], files: [file("a"), file("b"), file("c")])
        return LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", folders: [CachedFolder(name: "Music", folders: [rock])]), playlists: nil)
    }

    @Test func theListingAndWhatPlaysFollowTheOrder() throws {
        let request = CacheRequest(op: .setOrder, path: "Music/Rock", picture: try JSONEncoder().encode(order(["c", "a"], 10)))
        let after = library.applying(request)
        #expect(after.siblings(of: "Music/Rock/a") == ["Music/Rock/c", "Music/Rock/a", "Music/Rock/b"])
        #expect(after.media(under: "Music/Rock").last == "Music/Rock/Live/z")
        #expect(FolderOrders.applied(after.orders ?? [:], to: library.root) == after.root)
        let back = after.ordering("Music/Rock", order([], 11))
        #expect(back.siblings(of: "Music/Rock/a") == ["Music/Rock/a", "Music/Rock/b", "Music/Rock/c"])
    }

    @Test func theNewestChangeWinsWhicheverServerHearsItFirst() {
        let a = ["x": order(["1"], 5), "y": order(["1"], 9)], b = ["x": order(["2"], 6), "y": order(["2"], 9)]
        #expect(FolderOrders.newest(a, b) == FolderOrders.newest(b, a))
        #expect(FolderOrders.newest(a, b)["x"]?.names == ["2"])
        #expect(library.ordering("Music/Rock", order(["b"], 9)).ordering("Music/Rock", order(["c"], 8)).siblings(of: "Music/Rock/a").first == "Music/Rock/b")
    }

    @Test func movingFilesKeepsAMixMadeOnTheMac() {
        let folder = CachedFolder(name: "F", folders: [CachedFolder(name: "S")], files: [file("a"), file("b"), file("new")])
        #expect(FolderOrders.placing(["b", "a", "new"], in: folder, was: ["a", "S", "gone", "b"]) == ["b", "S", "a", "new"])
        #expect(FolderOrders.placing(["b", "a", "new"], in: folder, was: []) == ["S", "b", "a", "new"])
    }

    @Test func aRenameKeepsThePlaceAndTheOrderInside() {
        let orders = ["Music": order(["Rock", "Jazz"], 1), "Music/Rock": order(["b", "a"], 1), "Music/Rock/Live": order(["z"], 1), "Music/Rocky": order(["q"], 1)]
        let after = FolderOrders.folderMoved(orders, from: "Music/Rock", to: "Music/Hard Rock")
        #expect(after["Music"]?.names == ["Hard Rock", "Jazz"] && after["Music/Hard Rock"]?.names == ["b", "a"])
        #expect(after["Music/Hard Rock/Live"]?.names == ["z"] && after["Music/Rock"] == nil && after["Music/Rocky"]?.names == ["q"])
        #expect(FolderOrders.itemRenamed(orders, from: "Music/Rock/b", to: "Music/Rock/c")["Music/Rock"]?.names == ["c", "a"])
        #expect(FolderOrders.itemRenamed(orders, from: "Music/Rock/b", to: "Music/Jazz/b") == orders)
    }
}
