//
//  MKVChoicesTests.swift
//  mediaworksTests
//
//  022, the MKV half (MKVChoices.swift): the sound and subtitle tracks an MKV offers, read from a made-up MKV built here.
//

#if os(macOS)
import Testing
import Foundation
@testable import mediaworks

struct MKVChoicesTests {
    /// One EBML element: its ID, an 8-byte size, its contents.
    private func element(_ id: UInt32, _ body: Data) -> Data {
        let idBytes = withUnsafeBytes(of: id.bigEndian) { Data($0.drop { $0 == 0 }) }
        return idBytes + Data([0x01]) + withUnsafeBytes(of: UInt64(body.count).bigEndian) { Data($0.suffix(7)) } + body
    }
    private func number(_ id: UInt32, _ n: UInt16) -> Data { element(id, Data([UInt8(n >> 8), UInt8(n & 0xFF)])) }
    private func text(_ id: UInt32, _ s: String) -> Data { element(id, Data(s.utf8)) }
    private func line(_ track: UInt8, at ms: UInt16, for length: UInt16, _ body: Data) -> Data {
        element(0xA0, element(0xA1, Data([0x80 | track, UInt8(ms >> 8), UInt8(ms & 0xFF), 0]) + body) + number(0x9B, length))
    }

    private func sample() throws -> URL {
        let packed = Data([0x78, 0x9C]) + (try (Data("Packed words".utf8) as NSData).compressed(using: .zlib) as Data)
        let tracks = element(0x1654AE6B,
            element(0xAE, number(0xD7, 1) + number(0x83, 1) + text(0x86, "V_VP9"))
            + element(0xAE, number(0xD7, 2) + number(0x83, 2) + text(0x86, "A_AAC") + text(0x22B59C, "ger") + number(0x88, 0))
            + element(0xAE, number(0xD7, 3) + number(0x83, 2) + text(0x86, "A_AAC"))
            + element(0xAE, number(0xD7, 4) + number(0x83, 17) + text(0x86, "S_TEXT/UTF8") + text(0x22B59C, "spa")
                      + element(0x6D80, element(0x6240, element(0x5034, number(0x4254, 0)))))
            + element(0xAE, number(0xD7, 5) + number(0x83, 17) + text(0x86, "S_HDMV/PGS")))
        let clusters = element(0x1F43B675, number(0xE7, 0) + line(4, at: 1000, for: 8000, packed))
            + element(0x1F43B675, number(0xE7, 30_000) + line(4, at: 500, for: 1000, packed))
        let url = FileManager.default.temporaryDirectory.appending(path: "choices-\(UUID().uuidString).mkv")
        try (element(0x1A45DFA3, Data()) + element(0x18538067, tracks + clusters)).write(to: url)
        return url
    }

    @Test func tracksAreReadAndOrdered() throws {
        let url = try sample()
        defer { try? FileManager.default.removeItem(at: url) }
        let mkv = try MKVDemuxer(url)
        try mkv.readHeader()
        #expect(mkv.audioTracks.map(\.number) == [3, 2])                    // the default one first
        #expect(mkv.audioTracks.map(MKVChoices.language) == ["en", "de"])   // none given means English
        #expect(mkv.subtitleTracks.filter(MKVChoices.isText).map(\.number) == [4])   // drawings are not offered
        #expect(MKVRemux.canConvert(url))
    }

    @Test func packedWordsAndAJumpIntoALine() throws {
        let url = try sample()
        defer { try? FileManager.default.removeItem(at: url) }
        let mkv = try MKVDemuxer(url)
        try mkv.readHeader()
        let track = try #require(mkv.subtitleTracks.first { $0.number == 4 })
        let s: Int64 = 1_000_000_000
        let first = MKVChoices.Line(from: s, to: 9 * s, text: "Packed words")
        #expect(MKVChoices.lines(url, track, from: 0, to: 6 * s) == [first])
        #expect(MKVChoices.lines(url, track, from: 6 * s, to: 12 * s) == [first])      // still showing
        #expect(MKVChoices.lines(url, track, from: 12 * s, to: 18 * s).isEmpty)
        #expect(MKVChoices.lines(url, track, from: 30 * s, to: 36 * s).map(\.from) == [30 * s + s / 2])
    }

    @Test func wordsAreCleaned() {
        func clean(_ s: String, _ codec: String = "S_TEXT/UTF8") -> String { MKVChoices.webVTT(Data(s.utf8), codec: codec) }
        #expect(clean("{\\an8}<i>Hi</i> <font color=\"red\">you</font> & 2 < 3\r\n\r\nagain") == "<i>Hi</i> you &amp; 2 &lt; 3\nagain")
        #expect(clean("0,0,Default,,0,0,0,,{\\b1}One, two\\NThree", "S_TEXT/ASS") == "One, two\nThree")
        #expect(clean("0,0,Default,,0,0,0,,{\\p1}m 0 0 l 9 9", "S_TEXT/ASS") == "")
        #expect(MKVChoices.plain("<i>Hi</i> &amp; 2 &lt; 3") == "Hi & 2 < 3")
    }

    @Test func linesInTurnAndSilence() {
        let turn = MKVChoices.inTurn([.init(from: 1, to: 4, text: "A"), .init(from: 3, to: 6, text: "B"), .init(from: 8, to: 9, text: "C")])
        #expect(turn.map(\.text) == ["", "A", "A\nB", "B", "", "C"])
        var track = MKVTrack()
        track.sampleRate = 48_000
        #expect(MKVChoices.filled([], from: 0, to: 6_000_000_000, track: track).count == 281)
        track.name = "Say \"hi\""
        #expect(MKVChoices.names([track, track]) == ["Say hi", "Say hi 2"])
    }
}
#endif
