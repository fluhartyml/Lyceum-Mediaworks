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

    // REM  Amber 05.018: credits are finished, the next episode comes up, the music videos are one card in the last place.
    private func library() -> LibrarySnapshot {
        func video(_ name: String, show: String? = nil, season: Int = 1, episode: Int = 0, kind: String? = nil, length: Double = 3000) -> CachedFile {
            var file = CachedFile(name: name, kind: "video")
            var info = CachedInfo()
            info.length = length; info.show = show; info.season = season; info.episode = episode > 0 ? episode : nil; info.mediaKind = kind
            file.info = info
            return file
        }
        let files = [video("movie.mp4"), video("s1e1.mp4", show: "Show", episode: 1), video("s1e2.mp4", show: "Show", episode: 2), video("s1e3.mp4", show: "Show", episode: 3),
                     video("m1.mp4", kind: "Music Video", length: 200), video("m2.mp4", kind: "Music Video", length: 200), video("m3.mp4", kind: "Music Video", length: 200)]
        return LibrarySnapshot(made: .now, macName: "Mac", root: CachedFolder(name: "L", files: files), playlists: nil)
    }

    @Test func theCreditsCountAsFinished() {
        let list = ["movie.mp4": ContinueEntry(opened: at(1))]
        // 3000 s long: the credits begin 120 s before the end (4%).
        #expect(ContinueList.paths(list, in: library()) { _ in .init(seconds: 2900, when: at(5)) } == [])
        #expect(ContinueList.paths(list, in: library()) { _ in .init(seconds: 2000, when: at(5)) } == ["movie.mp4"])
    }

    @Test func leavingDuringTheCreditsQueuesTheNextEpisode() {
        let list = ["s1e1.mp4": ContinueEntry(opened: at(1))]
        let places = ["s1e1.mp4": PlayPositions.Mark(seconds: 2950, when: at(5))]
        let cards = ContinueList.cards(list, in: library()) { places[$0] }
        #expect(cards == [ContinueCard(path: "s1e2.mp4", sources: ["s1e1.mp4"], isNext: true)])
        // The next episode started: it is listed itself, once.
        let both = places.merging(["s1e2.mp4": .init(seconds: 100, when: at(9))]) { a, _ in a }
        #expect(ContinueList.paths(list.merging(["s1e2.mp4": ContinueEntry(opened: at(9))]) { a, _ in a }, in: library()) { both[$0] } == ["s1e2.mp4"])
        // The last episode has none after it.
        let last = ["s1e3.mp4": PlayPositions.Mark(seconds: 2950, when: at(5))]
        #expect(ContinueList.paths(["s1e3.mp4": ContinueEntry(opened: at(1))], in: library()) { last[$0] } == [])
    }

    @Test func musicVideosAreOneCardInTheLastPlace() {
        let list = Dictionary(uniqueKeysWithValues: ["movie.mp4", "m1.mp4", "m2.mp4"].map { ($0, ContinueEntry(opened: at(1))) })
        let places = ["movie.mp4": PlayPositions.Mark(seconds: 100, when: at(5)), "m1.mp4": .init(seconds: 50, when: at(10)), "m2.mp4": .init(seconds: 60, when: at(20))]
        let cards = ContinueList.cards(list, in: library()) { places[$0] }
        #expect(cards.map(\.path) == ["movie.mp4", "m2.mp4"])
        // It resumes the last one watched, then the rest of the playlist in order.
        #expect(cards.last?.queue == ["m2.mp4", "m3.mp4"] && cards.last?.sources.sorted() == ["m1.mp4", "m2.mp4"])
    }

}
