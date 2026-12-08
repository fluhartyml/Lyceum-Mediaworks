// REM  Mac only — the Mac that holds the file reads it.
#if os(macOS)
//
//  MKVChoices.swift
//  mediaworks
//
//  022 — SUBTITLES AND AUDIO LANGUAGE, the MKV half. The MKV reader kept one sound track and dropped every subtitle. Now a
//  live MKV offers its other AAC sound tracks and its text subtitles as HLS renditions, which is Apple's way: Apple's player
//  builds its own menu from the list, and shows none when the file has no choices.
//
// REM  HIS RULING, 2026-12-08: "apple trumps the custom code". So there is no menu of ours here, only the standard lists.
// REM  THE MAIN SOUND stays inside the picture's pieces, so a file with one sound track plays exactly as it did before.
// REM  EACH PIECE IS READ ON ITS OWN: jump to its place in the file, take that track's 6 seconds, done. The file is only read.
// REM  PICTURE SUBTITLES (Blu-ray PGS, DVD VobSub) are drawings, not words, and HLS carries words only. They are not offered.
//

import Foundation
import AVFoundation

nonisolated enum MKVChoices {
    static func isText(_ track: MKVTrack) -> Bool {
        ["S_TEXT/UTF8", "S_TEXT/ASCII", "S_TEXT/ASS", "S_TEXT/SSA", "S_ASS", "S_SSA", "S_TEXT/WEBVTT", "D_WEBVTT/SUBTITLES"].contains(track.codec)
            && track.packing != .unknown
    }

    // MARK: The list Apple's player reads

    /// "a3" is sound track 3, "s4" is subtitle track 4.
    static func track(_ name: String, in source: LiveSource) -> (MKVTrack, isSound: Bool)? {
        guard let kind = name.first, let number = UInt64(name.dropFirst()) else { return nil }
        if kind == "a" { return source.otherAudio.first { $0.number == number }.map { ($0, true) } }
        if kind == "s" { return source.subtitles.first { $0.number == number }.map { ($0, false) } }
        return nil
    }

    // REM  MKV writes some languages by their older library codes; Apple's list wants the modern tag ("de", not "ger").
    private static let older = ["alb": "sq", "arm": "hy", "baq": "eu", "bur": "my", "chi": "zh", "cze": "cs", "dut": "nl", "fre": "fr",
                                "geo": "ka", "ger": "de", "gre": "el", "ice": "is", "mac": "mk", "mao": "mi", "may": "ms", "per": "fa",
                                "rum": "ro", "slo": "sk", "tib": "bo", "wel": "cy"]

    /// The language as a modern tag, or nil when the file says it is not known.
    static func language(_ track: MKVTrack) -> String? {
        let code = track.languageTag.flatMap { $0.isEmpty ? nil : $0 } ?? track.language
        if ["", "und", "zxx", "mis", "mul"].contains(code) { return nil }
        return older[code] ?? Locale.Language(identifier: code).minimalIdentifier
    }

    /// A name for every track, no two alike (the list requires it).
    static func names(_ tracks: [MKVTrack]) -> [String] {
        var used: Set<String> = []
        return tracks.enumerated().map { i, track in
            let own = (track.name ?? "").filter { $0 != "\"" && !$0.isNewline }.trimmingCharacters(in: .whitespaces)
            let base = !own.isEmpty ? own : language(track).flatMap { Locale.current.localizedString(forIdentifier: $0) } ?? "Track \(i + 1)"
            var name = base, n = 2
            while !used.insert(name).inserted { name = "\(base) \(n)"; n += 1 }
            return name
        }
    }

    static func listLines(_ source: LiveSource, query: String) -> [String] {
        var lines: [String] = []
        func tongue(_ track: MKVTrack) -> String { language(track).map { ",LANGUAGE=\"\($0)\"" } ?? "" }
        if let main = source.mainAudio, !source.otherAudio.isEmpty {
            let all = [main] + source.otherAudio
            for (i, (track, name)) in zip(all, names(all)).enumerated() {
                // The main sound has no address of its own: it is inside the picture's pieces.
                lines.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"sound\",NAME=\"\(name)\"\(tongue(track)),AUTOSELECT=YES,DEFAULT=\(i == 0 ? "YES" : "NO"),"
                             + "CHANNELS=\"\(track.channels)\"" + (i == 0 ? "" : ",URI=\"a\(track.number).m3u8?\(query)\""))
            }
        }
        // REM  DEFAULT=NO: subtitles start off. The device's own caption settings may still turn them on, which is Apple's rule.
        for (track, name) in zip(source.subtitles, names(source.subtitles)) {
            lines.append("#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"words\",NAME=\"\(name)\"\(tongue(track)),AUTOSELECT=YES,DEFAULT=NO,"
                         + "FORCED=\(track.isForced ? "YES" : "NO")"
                         + (track.isForHardOfHearing ? ",CHARACTERISTICS=\"public.accessibility.transcribes-spoken-dialog,public.accessibility.describes-music-and-sound\"" : "")
                         + ",URI=\"s\(track.number).m3u8?\(query)\"")
        }
        return lines
    }

    // MARK: Reading one track's part of the file

    typealias Frame = (ns: Int64, shownFor: Int64?, data: Data)

    /// The track's frames that start in `from ..< to` (ns), with how long each stays up when the file says.
    static func frames(_ url: URL, track: UInt64, from: Int64, to: Int64) -> [Frame] {
        guard let mkv = try? MKVDemuxer(url), (try? mkv.readHeader()) != nil else { return [] }
        // Tracks are woven together only roughly, so the reading starts a little early and ends a little late.
        let slack: Int64 = 2_000_000_000
        mkv.seek(toNs: max(0, from - slack), track: mkv.videoTrack?.number ?? track)
        mkv.stepOver(toNs: max(0, from - slack))
        var found: [Frame] = []
        while let (number, ns, _, data) = try? mkv.nextFrame() {
            if ns > to + slack { break }
            if number == track, ns >= from, ns < to { found.append((ns, mkv.shownFor, data)) }
        }
        return found
    }

    private static func span(_ index: Int) -> (from: Int64, to: Int64) {
        let piece = Int64(LiveSource.pieceSeconds * 1e9)
        return (Int64(index) * piece, Int64(index + 1) * piece)
    }

    // MARK: Sound

    private final class Pieces: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
        var opening = Data(), piece = Data()
        func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType, segmentReport: AVAssetSegmentReport?) {
            if segmentType == .initialization { opening = data } else { piece += data }
        }
    }

    /// One AAC frame of silence, by number of channels.
    private static let silence: [Int: [UInt8]] = [
        1: [0x00, 0xC8, 0x00, 0x80, 0x23, 0x80],
        2: [0x21, 0x00, 0x49, 0x90, 0x02, 0x19, 0x00, 0x23, 0x80],
        6: [0x00, 0xC8, 0x00, 0x80, 0x20, 0x84, 0x01, 0x26, 0x40, 0x08, 0x64, 0x00, 0x82, 0x30, 0x04, 0x99, 0x00, 0x21, 0x90, 0x02,
            0x00, 0xB2, 0x00, 0x20, 0x08, 0xE0],
    ]

    /// The frames with silence where the track has a hole, through to the end of the piece.
    // REM  A sound track that ends before the picture (or starts late) left pieces with nothing in them, and Apple's player
    // REM  waited on them for good: a jump past the end of the sound never landed (seen 2026-12-08).
    static func filled(_ frames: [(ns: Int64, data: Data)], from: Int64, to: Int64, track: MKVTrack) -> [(ns: Int64, data: Data)] {
        guard let quiet = silence[track.channels].map({ Data($0) }) else { return frames }
        let length = Int64(1024e9 / track.sampleRate)
        var all: [(ns: Int64, data: Data)] = [], at = from
        func fill(to end: Int64) { while at + length <= end { all.append((at, quiet)); at += length } }
        for frame in frames {
            if frame.ns - at > 2 * length { fill(to: frame.ns) }
            all.append(frame)
            at = frame.ns + length
        }
        if to - at > 2 * length { fill(to: to) }
        return all
    }

    /// Six seconds of one sound track, untouched, with silence in any hole.
    static func soundPiece(_ source: LiveSource, _ track: MKVTrack, _ index: Int) -> (opening: Data, piece: Data)? {
        let (from, to) = span(index)
        guard let asc = track.codecPrivate,
              let format = try? MKVRemux.aacFormat(asc: asc, sampleRate: track.sampleRate, channels: track.channels) else { return nil }
        let length = CMTime(value: 1024, timescale: CMTimeScale(track.sampleRate))
        let sound = frames(source.url, track: track.number, from: from, to: to).map { (ns: $0.ns, data: $0.data) }
        let end = min(to, Int64(source.duration * 1e9))
        let samples = filled(sound, from: from, to: end, track: track).compactMap {
            MKVRemux.sampleBuffer($0.data, format: format, pts: CMTime(value: $0.ns, timescale: 1_000_000_000), duration: length)
        }
        guard !samples.isEmpty else { return nil }
        let start = CMTime(value: from, timescale: 1_000_000_000)
        let pieces = Pieces()
        let writer = AVAssetWriter(contentType: .mpeg4Movie)
        writer.outputFileTypeProfile = .mpeg4AppleHLS
        writer.preferredOutputSegmentInterval = .indefinite
        writer.initialSegmentStartTime = start
        writer.delegate = pieces
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: start)
        for sample in samples {
            var waited = 0
            while !input.isReadyForMoreMediaData, waited < 2000 { usleep(1000); waited += 1 }
            guard input.append(sample) else { writer.cancelWriting(); return nil }
        }
        input.markAsFinished()
        let finished = Gate<Void>()
        writer.finishWriting { finished.open(()) }
        finished.wait()
        return writer.status == .completed ? (pieces.opening, pieces.piece) : nil
    }

    /// The sound settings every player reads first, from the first piece that has sound.
    static func soundOpening(_ source: LiveSource, _ track: MKVTrack) -> Data? {
        for n in 0..<min(20, source.pieceCount) { if let made = soundPiece(source, track, n) { return made.opening } }
        return nil
    }

    // MARK: Words

    struct Line: Equatable { var from: Int64, to: Int64, text: String }

    /// The subtitles on screen at any time in `from ..< to`, as WebVTT text.
    static func lines(_ url: URL, _ track: MKVTrack, from: Int64, to: Int64) -> [Line] {
        // REM  A line that came up before this piece and is still showing belongs in it too, so a jump lands on its words.
        lines(frames(url, track: track.number, from: max(0, from - 10_000_000_000), to: to), track).filter { $0.to > from }
    }

    static func lines(_ found: [Frame], _ track: MKVTrack) -> [Line] {
        found.enumerated().compactMap { i, frame in
            // No length given: up until the next one, five seconds at most.
            let next = i + 1 < found.count ? found[i + 1].ns : .max
            let end = frame.shownFor.map { frame.ns + $0 } ?? min(next, frame.ns + 5_000_000_000)
            let text = webVTT(frame.data, codec: track.codec)
            return end > frame.ns && !text.isEmpty ? Line(from: frame.ns, to: end, text: text) : nil
        }
    }

    static func subtitlePiece(_ source: LiveSource, _ track: MKVTrack, _ index: Int) -> String {
        let (from, to) = span(index)
        func clock(_ ns: Int64) -> String {
            let ms = ns / 1_000_000
            return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
        }
        return "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n\n"
            + lines(source.url, track, from: from, to: to).map { "\(clock($0.from)) --> \(clock($0.to))\n\($0.text)\n\n" }.joined()
    }

    /// One subtitle as WebVTT text: italics, bold and underline stay, other styling goes.
    static func webVTT(_ data: Data, codec: String) -> String {
        var text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\0", with: "")
        func swap(_ pattern: String, _ with: String) { text = text.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive]) }
        if codec.hasSuffix("WEBVTT") || codec.hasPrefix("D_WEBVTT") {
            // The older WebM form puts the line's name and settings first.
            if codec.hasPrefix("D_") { text = text.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false).dropFirst(2).joined() }
        } else {
            if codec.hasSuffix("ASS") || codec.hasSuffix("SSA") {
                // Order, layer, style, speaker, three margins, effect, then the words.
                let parts = text.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
                guard parts.count == 9 else { return "" }
                text = String(parts[8])
                if text.range(of: #"\{[^}]*\\p[1-9]"#, options: .regularExpression) != nil { return "" }      // a drawing, not words
                swap(#"\\N"#, "\n")
                text = text.replacingOccurrences(of: "\\h", with: " ")
            }
            swap(#"\{\\[^}]*\}"#, "")
            swap(#"<(/?)([ibu])>"#, "\u{E000}$1$2\u{E001}")          // kept safe while the rest is cleaned
            swap(#"</?[a-z][^>]*>"#, "")
            for (a, b) in [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\u{E000}", "<"), ("\u{E001}", ">")] { text = text.replacingOccurrences(of: a, with: b) }
        }
        // An empty line would end the subtitle early.
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Words inside an MP4 (the Transcode window)

    /// Every line of each track, from one reading of the whole file.
    static func allLines(_ url: URL, _ tracks: [MKVTrack]) -> [[Line]] {
        var found: [UInt64: [Frame]] = [:]
        if let mkv = try? MKVDemuxer(url), (try? mkv.readHeader()) != nil {
            while let (number, ns, _, data) = try? mkv.nextFrame() {
                if tracks.contains(where: { $0.number == number }) { found[number, default: []].append((ns, mkv.shownFor, data)) }
            }
        }
        return tracks.map { lines(found[$0.number] ?? [], $0) }
    }

    /// The lines end to end from zero, as an MP4 needs them: nothing overlaps (two at once become one), and the quiet
    /// stretches between are empty lines.
    static func inTurn(_ lines: [Line]) -> [Line] {
        let marks = Set(lines.flatMap { [$0.from, $0.to] } + [0]).sorted()
        var showing: [Line] = [], waiting = lines.sorted { $0.from < $1.from }[...]
        return zip(marks, marks.dropFirst()).map { from, to in
            showing.removeAll { $0.to <= from }
            while let next = waiting.first, next.from <= from { showing.append(next); waiting.removeFirst() }
            return Line(from: from, to: to, text: showing.map(\.text).joined(separator: "\n"))
        }
    }

    static func plain(_ text: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")].reduce(text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)) {
            $0.replacingOccurrences(of: $1.0, with: $1.1)
        }
    }

    /// MP4's own subtitle format ("tx3g"): white words, centered at the bottom.
    static func mp4Format(width: Int, height: Int) throws -> CMFormatDescription {
        func two(_ n: Int) -> [UInt8] { [UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)] }
        let font = Array("Helvetica".utf8)
        let fonts = two(0) + two(13 + font.count) + Array("ftab".utf8) + two(1) + two(1) + [UInt8(font.count)] + font
        var body = Array("tx3g".utf8) + [0, 0, 0, 0, 0, 0] + two(1) + [0, 0, 0, 0]
        body += [1, 0xFF, 0, 0, 0, 0]                                                    // centered, bottom, clear background
        body += two(height * 4 / 5) + two(0) + two(height) + two(width)                  // where the words go
        body += two(0) + two(0) + two(1) + [0, UInt8(min(255, max(12, height / 20)))] + [255, 255, 255, 255] + fonts
        let entry = Data(two(0) + two(body.count + 4) + body)
        var format: CMFormatDescription?
        let status = entry.withUnsafeBytes {
            CMTextFormatDescriptionCreateFromBigEndianTextDescriptionData(allocator: nil, bigEndianTextDescriptionData: $0.bindMemory(to: UInt8.self).baseAddress!,
                                                                          size: entry.count, flavor: nil, mediaType: kCMMediaType_Subtitle,
                                                                          formatDescriptionOut: &format)
        }
        guard status == noErr, let format else { throw MKVProblem.broken("The subtitle description could not be made (\(status)).") }
        return format
    }
}
#endif
