// REM  Not on Apple TV — it has no inspector, and the Macs send it its posters.
#if !os(tvOS)
//
//  MKVPicture.swift
//  mediaworks
//
//  THE POSTER INSIDE AN MKV — his word, 2026-12-11: "i want the poster inside the mkv file."
//
// REM  Apple's frameworks cannot open an MKV, so Mediaworks reads and writes the poster itself, the MKV standard's way: an
// REM  attached file named cover.jpg or cover.png. The film is never copied and its pictures and sound are never touched.
// REM
// REM  HOW AN MKV IS LAID OUT: one big "Segment" holding a small index (the SeekHead), usually with spare room (a Void)
// REM  right after it, then the film, then more index.
// REM
// REM  THE SAVE, as MP4Tags.swift does it:
// REM  1. Append the poster after the end of the file. Nothing points to it yet, so the film plays as before.
// REM  2. Make the Segment longer to take it in, and list it in the SeekHead (the spare room gives way). An older poster's
// REM     place becomes spare room.
// REM  3. Read it back. If anything is wrong, every changed byte is put back and the file is cut to its old length.
// REM  A file that can't take this — no spare room, no stated length, anything after the Segment — is refused, unchanged.
//

import Foundation

nonisolated enum MKVPicture {
    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ why: String) { errorDescription = why + " The file is unchanged." }
    }

    static func isMKV(_ url: URL) -> Bool { url.pathExtension.lowercased() == "mkv" }

    /// The poster's bytes, or nil when the file has none. Small reads only.
    static func read(_ url: URL) -> Data? {
        guard isMKV(url), let file = try? File(url, writing: false), let layout = try? Layout(file) else { return nil }
        for attachments in layout.attachments {
            if let cover = try? files(in: attachments, of: file).first(where: \.isCover) {
                return try? file.bytes(at: cover.dataAt, Int(cover.dataSize))
            }
        }
        return nil
    }

    /// Whether `save` can put a poster into this file.
    static func canSave(_ url: URL) -> Bool {
        guard isMKV(url), let file = try? File(url, writing: false), let layout = try? Layout(file) else { return false }
        return (try? layout.plan(file, attachmentsAt: file.size, adding: 1_000_000)) != nil
    }

    /// Puts `picture` into the file as its poster, in place of any other; nil takes the poster out.
    static func save(_ url: URL, picture: Data?, isPNG: Bool) throws {
        let file = try File(url, writing: true)
        let layout = try Layout(file)
        // Other attached files (a subtitle's fonts) come along untouched.
        var contents = Data()
        for attachments in layout.attachments {
            for other in try files(in: attachments, of: file) where !other.isCover {
                contents += try file.bytes(at: other.at, Int(other.total))
            }
        }
        if let picture { contents += attachedFile(picture, isPNG: isPNG) }
        let added = contents.isEmpty ? Data() : element([0x19, 0x41, 0xA4, 0x69], contents)
        let patches = try layout.plan(file, attachmentsAt: added.isEmpty ? nil : file.size, adding: UInt64(added.count))
            + layout.attachments.map { Patch(at: $0.at, bytes: voidHeader($0.total)) }

        let oldSize = file.size
        let before = try patches.map { Patch(at: $0.at, bytes: try file.bytes(at: $0.at, $0.bytes.count)) }
        do {
            try file.write(added, at: oldSize)
            try file.synchronize()
            for patch in patches { try file.write(patch.bytes, at: patch.at) }
            try file.synchronize()
            let check = try Layout(File(url, writing: false))
            guard read(url) == picture, check.segmentEnd == oldSize + UInt64(added.count), check.firstCluster == layout.firstCluster else {
                throw Problem("The poster did not read back.")
            }
        } catch {
            for patch in before { try file.write(patch.bytes, at: patch.at) }
            try file.truncate(to: oldSize)
            try file.synchronize()
            throw error is Problem ? error : Problem("The poster was not saved (\(error.localizedDescription)).")
        }
    }

    // MARK: Attached files

    private struct Attached { let at, total, dataAt, dataSize: UInt64; let isCover: Bool }

    /// The files attached in an Attachments element. The cover is one, at most.
    private static func files(in attachments: Element, of file: File) throws -> [Attached] {
        var found: [(part: Element, name: String, isPicture: Bool, data: Element)] = []
        for part in try file.children(of: attachments) where part.id == 0x61A7 {
            var name = "", kind = "", data: Element?
            for piece in try file.children(of: part) {
                switch piece.id {
                case 0x466E: name = try file.text(piece)
                case 0x4660: kind = try file.text(piece)
                case 0x465C: data = piece
                default: break
                }
            }
            guard let data else { throw Problem("One of its attached files is damaged.") }
            found.append((part, name.lowercased(), kind.lowercased().hasPrefix("image/"), data))
        }
        // The standard's name first; otherwise any attached picture that isn't one of its small or wide kinds.
        let cover = found.firstIndex { $0.isPicture && $0.name.hasPrefix("cover.") }
            ?? found.firstIndex { $0.isPicture && !$0.name.hasPrefix("small_cover") && !$0.name.hasPrefix("cover_land") }
        return found.enumerated().map {
            Attached(at: $1.part.at, total: $1.part.total, dataAt: $1.data.body, dataSize: $1.data.size, isCover: $0 == cover)
        }
    }

    private static func attachedFile(_ picture: Data, isPNG: Bool) -> Data {
        let id = UInt64.random(in: 1 ... .max)
        return element([0x61, 0xA7], element([0x46, 0x6E], Data((isPNG ? "cover.png" : "cover.jpg").utf8))
                       + element([0x46, 0x60], Data((isPNG ? "image/png" : "image/jpeg").utf8))
                       + element([0x46, 0xAE], number(id))
                       + element([0x46, 0x5C], picture))
    }

    // MARK: The file's layout

    private struct Patch { let at: UInt64; let bytes: Data }

    private struct Layout {
        let segment: Element
        var seekHead: Element?
        /// The spare room right after the SeekHead.
        var spare: Element?
        var firstCluster: UInt64 = 0
        var attachments: [Element] = []
        var segmentEnd: UInt64 { segment.body + segment.size }

        init(_ file: File) throws {
            let head = try file.element(at: 0)
            guard head.id == 0x1A45DFA3 else { throw Problem("It is not an MKV.") }
            segment = try file.element(at: head.end)
            guard segment.id == 0x18538067 else { throw Problem("It is not an MKV.") }
            let end = min(segment.end, file.size)
            var at = segment.body
            while at < end {
                let part = try file.element(at: at)
                if part.id == 0x1F43B675 { firstCluster = at; break }
                if part.id == 0x114D9B74, seekHead == nil { seekHead = part }
                else if part.id == 0xEC, spare == nil, part.at == seekHead?.end { spare = part }
                else if part.id == 0x1941A469 { attachments.append(part) }
                at = part.end
            }
            if let seekHead {
                for place in try Self.targets(seekHead, file, segment.body, depth: 0) where !attachments.contains(where: { $0.at == place }) {
                    if let part = try? file.element(at: place), part.id == 0x1941A469, part.end <= end { attachments.append(part) }
                }
            }
        }

        /// Where a SeekHead says the Attachments are, following one SeekHead to another.
        private static func targets(_ seekHead: Element, _ file: File, _ base: UInt64, depth: Int) throws -> [UInt64] {
            var out: [UInt64] = []
            for entry in try file.children(of: seekHead) where entry.id == 0x4DBB {
                let (target, place) = try self.entry(entry, file)
                if target == 0x1941A469 { out.append(base + place) }
                if target == 0x114D9B74, depth < 2, base + place != seekHead.at,
                   let next = try? file.element(at: base + place), next.id == target {
                    out += (try? targets(next, file, base, depth: depth + 1)) ?? []
                }
            }
            return out
        }

        private static func entry(_ entry: Element, _ file: File) throws -> (UInt32, UInt64) {
            var target: UInt64 = 0, place: UInt64 = 0
            for part in try file.children(of: entry) {
                if part.id == 0x53AB { target = try file.number(part) }
                if part.id == 0x53AC { place = try file.number(part) }
            }
            return (UInt32(truncatingIfNeeded: target), place)
        }

        /// The bytes to change so the Segment takes in `adding` more bytes, with the Attachments at `attachmentsAt`.
        func plan(_ file: File, attachmentsAt: UInt64?, adding: UInt64) throws -> [Patch] {
            guard !segment.isUnknownSize else { throw Problem("This MKV does not say how long it is, so a poster can't be added.") }
            guard segmentEnd == file.size else { throw Problem("This MKV is incomplete, or has something after its end, so a poster can't be added.") }
            guard let seekHead, firstCluster > 0 else { throw Problem("This MKV has no index to list a poster in.") }
            let size = segment.size + adding
            guard let newSize = vint(size, length: segment.sizeLength) else { throw Problem("This MKV has no room to grow.") }
            var entries = Data()
            for part in try file.children(of: seekHead) where part.id == 0x4DBB {
                if try Self.entry(part, file).0 == 0x1941A469 { continue }
                entries += try file.bytes(at: part.at, Int(part.total))
            }
            if let attachmentsAt {
                entries += element([0x4D, 0xBB], element([0x53, 0xAB], Data([0x19, 0x41, 0xA4, 0x69]))
                                   + element([0x53, 0xAC], number(attachmentsAt - segment.body)))
            }
            var head = element([0x11, 0x4D, 0x9B, 0x74], entries)
            let room = seekHead.total + (spare?.total ?? 0)
            let left = Int64(room) - Int64(head.count)
            guard left == 0 || left >= 2 else { throw Problem("This MKV has no spare room in its index, so a poster can't be added.") }
            if left > 0 { head += voidHeader(UInt64(left)) }
            return [Patch(at: segment.body - UInt64(segment.sizeLength), bytes: newSize), Patch(at: seekHead.at, bytes: head)]
        }
    }

    private struct Element {
        let id: UInt32, at: UInt64, idLength: Int, sizeLength: Int, size: UInt64, isUnknownSize: Bool
        var body: UInt64 { at + UInt64(idLength + sizeLength) }
        var end: UInt64 { body + size }
        var total: UInt64 { end - at }
    }

    private final class File {
        private let handle: FileHandle
        let size: UInt64

        init(_ url: URL, writing: Bool) throws {
            handle = writing ? try FileHandle(forUpdating: url) : try FileHandle(forReadingFrom: url)
            size = try handle.seekToEnd()
        }
        deinit { try? handle.close() }

        func bytes(at offset: UInt64, _ count: Int) throws -> Data {
            try handle.seek(toOffset: offset)
            guard count >= 0, let data = try handle.read(upToCount: count) ?? (count == 0 ? Data() : nil), data.count == count else {
                throw Problem("The MKV ends early.")
            }
            return data
        }
        func write(_ data: Data, at offset: UInt64) throws { try handle.seek(toOffset: offset); try handle.write(contentsOf: data) }
        func truncate(to size: UInt64) throws { try handle.truncate(atOffset: size) }
        func synchronize() throws { try handle.synchronize() }

        func element(at offset: UInt64) throws -> Element {
            guard offset < size else { throw Problem("The MKV ends early.") }
            let head = [UInt8](try bytes(at: offset, Int(min(12, size - offset))))
            let idLength = head[0].leadingZeroBitCount + 1
            guard idLength <= 4, head.count > idLength else { throw Problem("The MKV is damaged.") }
            let id = head[..<idLength].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let sizeLength = head[idLength].leadingZeroBitCount + 1
            guard sizeLength <= 8, head.count >= idLength + sizeLength else { throw Problem("The MKV is damaged.") }
            let all: UInt64 = 1 << UInt64(7 * sizeLength)
            let value = head[idLength..<(idLength + sizeLength)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) } & (all - 1)
            let unknown = value == all - 1
            return Element(id: id, at: offset, idLength: idLength, sizeLength: sizeLength,
                           size: unknown ? size - offset - UInt64(idLength + sizeLength) : value, isUnknownSize: unknown)
        }
        func children(of parent: Element) throws -> [Element] {
            var out: [Element] = [], at = parent.body
            while at < parent.end {
                let child = try element(at: at)
                guard child.end <= parent.end else { throw Problem("The MKV is damaged.") }
                out.append(child)
                at = child.end
            }
            return out
        }
        func text(_ e: Element) throws -> String { String(decoding: try bytes(at: e.body, Int(min(e.size, 4096))).prefix { $0 != 0 }, as: UTF8.self) }
        func number(_ e: Element) throws -> UInt64 {
            guard e.size <= 8 else { throw Problem("The MKV is damaged.") }
            return try bytes(at: e.body, Int(e.size)).reduce(0) { $0 << 8 | UInt64($1) }
        }
    }

    // MARK: Making the pieces

    private static func number(_ value: UInt64) -> Data { Data((0..<8).map { UInt8(truncatingIfNeeded: value >> UInt64(56 - 8 * $0)) }) }

    /// A size, in exactly `length` bytes. Nil when it doesn't fit (all ones means "unknown").
    private static func vint(_ value: UInt64, length: Int) -> Data? {
        let all: UInt64 = 1 << UInt64(7 * length)
        guard value < all - 1 else { return nil }
        return number(value | all).suffix(length)
    }

    private static func element(_ id: [UInt8], _ body: Data) -> Data { Data(id) + vint(UInt64(body.count), length: 8)! + body }

    /// The first bytes of spare room `total` bytes long (2 or more); what follows them can be anything.
    private static func voidHeader(_ total: UInt64) -> Data {
        let length = total <= 128 ? 1 : 8
        return Data([0xEC]) + vint(total - 1 - UInt64(length), length: length)!
    }
}
#endif
