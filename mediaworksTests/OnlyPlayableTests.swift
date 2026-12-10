//
//  OnlyPlayableTests.swift
//  mediaworksTests
//
//  Line 054: iPhone, iPad and Apple TV list only video and audio; the Mac's own listing is untouched.
//

import Testing
import Foundation
@testable import mediaworks

struct OnlyPlayableTests {
    private func library() -> LibrarySnapshot {
        let notes = CachedFolder(name: "Notes", files: [CachedFile(name: "readme.txt", kind: "other")])
        let empty = CachedFolder(name: "New Folder")
        let music = CachedFolder(name: "Music", folders: [notes], files: [CachedFile(name: "song.m4a", kind: "audio"), CachedFile(name: "cover.txt", kind: "other")])
        return LibrarySnapshot(made: .now, macName: "HomeLAB B",
                               root: CachedFolder(name: "", folders: [music, empty], files: [CachedFile(name: "m.mp4", kind: "video")]))
    }

    @Test func onlyVideoAndAudioAreListed() {
        let shown = library().forOtherDevices()
        #expect(shown.root.files.map(\.name) == ["m.mp4"])
        #expect(shown.folder(at: "Music")?.files.map(\.name) == ["song.m4a"])
    }

    @Test func aFolderOfOnlyOtherFilesGoesAnEmptyOneStays() {
        let shown = library().forOtherDevices()
        #expect(shown.folder(at: "Music/Notes") == nil)
        #expect(shown.folder(at: "New Folder") != nil)
    }

    @Test func theMacsOwnListingKeepsEverything() {
        #expect(library().folder(at: "Music")?.files.count == 2)
    }
}
