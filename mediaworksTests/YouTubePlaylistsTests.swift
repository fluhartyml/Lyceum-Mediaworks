//
//  YouTubePlaylistsTests.swift
//  mediaworksTests
//
//  Line 055 (YouTubePlaylists.swift): reading the playlist list and the map, and changing one map line.
//

import Testing
import Foundation
@testable import mediaworks

struct YouTubePlaylistsTests {
    private let funny = YouTubePlaylist(id: "PLJQkNOcQaL9E", title: "Funny")
    private let pelican = YouTubePlaylist(id: "PLnew000000001", title: "Pelican")

    private let map = """
    # Grok's comments stay
    PLJQkNOcQaL9E | Funny | Funny

    PLKX-QT1mpxgE | To Download | AUTO
    PLxxxxxxxxxxxxx | Some | Playlist | NONE
    PLsubs00000001 | Linux | SUBSCRIPTIONS
    """

    @Test func listKeysOnTheIDAndSkipsOddLines() {
        let list = "\u{FEFF}PL1\tmeditation and relaxation\nPL2\tmeditation and relaxation\nno tab here\n\tno id\nPL1\tagain\n"
        let found = YouTubePlaylistFiles.playlists(list)
        #expect(found.map(\.id) == ["PL1", "PL2"])
        #expect(found.allSatisfy { $0.title == "meditation and relaxation" })
    }

    @Test func mapReadsEveryDestinationAndAPipeInTheName() {
        let found = YouTubePlaylistFiles.destinations(map)
        #expect(found["PLJQkNOcQaL9E"] == .folder("Funny"))
        #expect(found["PLKX-QT1mpxgE"] == .automatic)
        #expect(found["PLxxxxxxxxxxxxx"] == .dontDownload)
        #expect(found["PLsubs00000001"] == .subscriptions)
        #expect(found[pelican.id] == nil)   // no line: the picker shows Automatic
        #expect(found.count == 4)
    }

    @Test func changingOneLineKeepsEverythingElse() {
        let after = YouTubePlaylistFiles.setting(.dontDownload, for: funny, in: map)
        #expect(after == map.replacingOccurrences(of: "PLJQkNOcQaL9E | Funny | Funny", with: "PLJQkNOcQaL9E | Funny | NONE"))
        #expect(YouTubePlaylistFiles.destinations(after)[funny.id] == .dontDownload)
    }

    @Test func aNewChoiceAddsOneLineAndAutomaticAddsNone() {
        #expect(YouTubePlaylistFiles.setting(.automatic, for: pelican, in: map) == map)
        let after = YouTubePlaylistFiles.setting(.folder("Home Lab"), for: pelican, in: map)
        #expect(after == map + "\nPLnew000000001 | Pelican | Home Lab\n")
        #expect(YouTubePlaylistFiles.destinations(after)[pelican.id] == .folder("Home Lab"))
        #expect(YouTubePlaylistFiles.setting(.subscriptions, for: pelican, in: "") == "PLnew000000001 | Pelican | SUBSCRIPTIONS\n")
    }

    @Test func automaticOnAnExistingLineWritesAUTO() {
        let after = YouTubePlaylistFiles.setting(.automatic, for: funny, in: map)
        #expect(after.contains("PLJQkNOcQaL9E | Funny | AUTO"))
        #expect(YouTubePlaylistFiles.destinations(after)[funny.id] == .automatic)
    }

    @Test func aTitleWithAPipeCannotSplitItsLine() {
        let odd = YouTubePlaylist(id: "PLodd", title: "A | B")
        let after = YouTubePlaylistFiles.setting(.dontDownload, for: odd, in: "")
        #expect(after == "PLodd | A / B | NONE\n")
        #expect(YouTubePlaylistFiles.destinations(after)["PLodd"] == .dontDownload)
    }
}
