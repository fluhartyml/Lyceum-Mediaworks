//
//  ContinueWatchingTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

struct ContinueWatchingTests {
    private func at(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }

    @Test func twoDevicesListsBecomeOneEitherWay() {
        let a = ["x": ContinueEntry(opened: at(5)), "y": ContinueEntry(opened: at(1), removed: at(2))]
        let b = ["y": ContinueEntry(opened: at(3)), "z": ContinueEntry(opened: at(4))]
        let all = ContinueList.merged(a, b)
        #expect(all == ContinueList.merged(b, a) && all.count == 3)
        #expect(all["y"]?.isListed == true)       // played again after it was removed
        #expect(ContinueList.merged(all, ["x": ContinueEntry(opened: at(5), removed: at(6))])["x"]?.isListed == false)
    }

    @Test func theOldestGoWhenTheListIsFull() {
        let many = Dictionary(uniqueKeysWithValues: (0..<150).map { ("\($0)", ContinueEntry(opened: at(Double($0)))) })
        let kept = ContinueList.merged(many, [:])
        #expect(kept.count == ContinueList.keep && kept["149"] != nil && kept["49"] == nil)
    }

    @Test func onlyHalfFinishedCheckedVideosNewestFirst() {
        var off = CachedFile(name: "off", kind: "video")
        off.checked = false
        let files = [CachedFile(name: "a", kind: "video"), CachedFile(name: "b", kind: "video"), CachedFile(name: "done", kind: "video"), CachedFile(name: "song", kind: "audio"), off]
        let library = LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", files: files), playlists: nil)
        let list = Dictionary(uniqueKeysWithValues: ["a", "b", "done", "song", "off", "gone", "never"].map { ($0, ContinueEntry(opened: at(1))) })
        let places = ["a": PlayPositions.Mark(seconds: 60, when: at(10)), "b": .init(seconds: 60, when: at(20)), "done": .init(seconds: 0, when: at(30)),
                      "song": .init(seconds: 60, when: at(40)), "off": .init(seconds: 60, when: at(50)), "gone": .init(seconds: 60, when: at(60))]
        #expect(ContinueList.paths(list, in: library) { places[$0] } == ["b", "a"])
    }
}
