//
//  TopShelfFeed.swift
//  mediaworks
//
//  Apple TV only: hands the Top Shelf extension the "Continue watching" list, and opens the title picked there.
//
// REM  AMBER A-042, his yes 2026-11-13 ("yes add both" — the Top Shelf extension target and the App Group):
// REM  "'Continue watching' on the Apple TV Top Shelf: the row above Mediaworks' icon on the home screen shows what you
// REM  were watching, with a progress bar on each title, from the stop points Mediaworks already saves."
// REM  · SINCE LINE 015 the list is ContinueWatching.paths: videos stopped partway on ANY device. Until then:
// REM  · THE LIST is PlayPositions.recent() — the same stop points Recently Viewed uses (A-040) — videos stopped partway
// REM    only (a song or a finished title has nothing to continue). Newest first, at most `count`.
// REM  · THE HAND-OFF: the extension is its own small program and can't see the app's settings, so this writes a small
// REM    file and each title's picture into the App Group's shared folder (group.com.lyceum.mediaworks), then tells tvOS
// REM    the shelf changed. The extension reads only that folder (Mediaworks Top Shelf/ContentProvider.swift).
// REM  · THE PICTURE is the file's own artwork from the Mac at full size (MacLibrary.artwork); if the Mac is out of
// REM    reach, the small row icon from the cache. Kept by a hash of the path, fetched once.
// REM  · OPENING: a title on the shelf opens mediaworks://open?path=…; Play on the remote opens …&play=1. Either way the
// REM    title plays from its stop point, with the rest of Continue Watching queued after it.
// REM  NEW TODAY — amber 2026-12-08 line 014: today's subscription videos not started yet, in a row of their own (today.json). Its day
// REM  goes with it, so the extension drops yesterday's row by itself. A pick there plays on through today's list.

import Foundation
import CryptoKit
#if os(tvOS)
import BackgroundTasks
import TVServices
#endif

/// One title on the shelf — the same shape is read by the extension (its copy lives in ContentProvider.swift).
nonisolated struct TopShelfItem: Codable, Sendable, Equatable {
    var path: String
    var title: String
    var seconds: Double
    var length: Double?
    /// The picture's file name in the shared folder, if one was saved.
    var image: String?
    /// "Movie", "TV Show", "Music Video" or nil — picks the tile's shape on the shelf (poster, poster, square; else 16:9).
    var kind: String? = nil
}

/// The New Today row, and the day it is for ("2026 12 08").
nonisolated struct TopShelfToday: Codable, Sendable, Equatable {
    var day: String
    var items: [TopShelfItem]
}

enum TopShelfFeed {
    static let appGroup = "group.com.lyceum.mediaworks"
    static let scheme = "mediaworks"
    /// Titles on the shelf — tvOS shows about this many in one row.
    static let count = 12

    /// The shared folder both the app and the extension can read.
    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("TopShelf", isDirectory: true)
    }

    /// The library path a shelf link points to, or nil if the link isn't one of ours.
    static func path(from url: URL) -> (path: String, play: Bool)? {
        guard url.scheme == scheme, url.host == "open",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let path = items.first(where: { $0.name == "path" })?.value, !path.isEmpty else { return nil }
        return (path, items.contains { $0.name == "play" && $0.value == "1" })
    }

    static func pictureName(_ path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".img"
    }

    /// Today's subscription videos not started yet, in the order the day plays — nil when the newest day is not today.
    static func newToday(_ snapshot: LibrarySnapshot, newestFirst: Bool, now: Date = .now, isNew: (String) -> Bool) -> TopShelfToday? {
        guard let feed = snapshot.subscriptions,
              let day = feed.days.first(where: { $0.date.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false }) else { return nil }
        let items = feed.paths(day, newestFirst: newestFirst).compactMap { path -> TopShelfItem? in
            guard let file = snapshot.file(at: path), file.isVideo, file.isChecked, isNew(path) else { return nil }
            return TopShelfItem(path: path, title: snapshot.shelfTitle(file), seconds: 0, length: file.info?.length, image: nil,
                                kind: snapshot.shelfKind(file))
        }
        return items.isEmpty ? nil : TopShelfToday(day: day.name, items: Array(items.prefix(count)))
    }

    #if os(tvOS)
    /// What New Today holds now, for this TV's marks and order.
    @MainActor
    static func newToday(_ snapshot: LibrarySnapshot) -> TopShelfToday? {
        newToday(snapshot, newestFirst: UserDefaults.standard.bool(forKey: SubscriptionOrder.key)) {
            PlayedMarks.shared.state($0, length: nil) == .new
        }
    }

    @MainActor private static var running = false
    @MainActor private static var waiting: LibrarySnapshot?

    /// Rewrites the shelf from the library, the stop points and the marks. Cheap when nothing changed; pictures are fetched once
    /// each. One at a time: a call made meanwhile runs after, so one never clears away a picture the other just saved.
    @MainActor
    static func refresh(_ snapshot: LibrarySnapshot?) async {
        guard let snapshot else { return }
        guard !running else { waiting = snapshot; return }
        running = true
        await write(snapshot)
        running = false
        if let next = waiting { waiting = nil; await refresh(next) }
    }

    @MainActor
    private static func write(_ snapshot: LibrarySnapshot) async {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func picture(_ path: String) async -> String? {
            let name = pictureName(path), picture = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: picture.path),
               let data = await MacLibrary.artwork(path) ?? snapshot.file(at: path)?.info?.thumbnail {
                try? data.write(to: picture, options: .atomic)
            }
            return FileManager.default.fileExists(atPath: picture.path) ? name : nil
        }
        var items: [TopShelfItem] = []
        for path in ContinueWatching.shared.paths(in: snapshot).prefix(count) {
            guard let file = snapshot.file(at: path) else { continue }
            items.append(TopShelfItem(path: path, title: snapshot.shelfTitle(file), seconds: PlayPositions.shared.local(path),
                                      length: file.info?.length, image: await picture(path), kind: snapshot.shelfKind(file)))
        }
        var today = newToday(snapshot)
        if var row = today {
            for i in row.items.indices { row.items[i].image = await picture(row.items[i].path) }
            today = row
        }

        func save(_ data: Data?, _ name: String) -> Bool {
            let file = folder.appendingPathComponent(name)
            guard let data, data != (try? Data(contentsOf: file)) else { return false }
            return (try? data.write(to: file, options: .atomic)) != nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let a = save(try? encoder.encode(items), "feed.json")
        let b = save(try? encoder.encode(today ?? TopShelfToday(day: "", items: [])), "today.json")
        guard a || b else { return }
        // REM  Pictures for titles that left the shelf go too, so the shared folder doesn't grow forever.
        let keep = Set((items + (today?.items ?? [])).compactMap(\.image))
        for old in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where old.hasSuffix(".img") && !keep.contains(old) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    // MARK: While Mediaworks is closed

    // REM  WORTH TRYING, NOT A PROMISE (his lock on line 014): tvOS decides if and when this runs.
    static let task = "com.lyceum.mediaworks.shelf"

    /// Asks tvOS for a look at the library in about an hour.
    static func askForLater() {
        let request = BGAppRefreshTaskRequest(identifier: task)
        request.earliestBeginDate = .now + 3600
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    static func backgroundLook() async {
        askForLater()
        guard let data = await MacLibrary.ask(CacheRequest(op: .get)),
              let fresh = try? LibraryCache.decoder.decode(LibrarySnapshot.self, from: data) else { return }
        try? data.write(to: LibraryCache.fileURL, options: .atomic)
        await refresh(fresh.forOtherDevices())
    }
    #endif
}

nonisolated extension LibrarySnapshot {
    fileprivate func shelfTitle(_ file: CachedFile) -> String { file.info?.title ?? (file.name as NSString).deletingPathExtension }

    // REM  HIS WORD 2026-12-10 08:3x: "use posters for movies and shows, square for music videos". The file's own Media Kind
    // REM  tag decides; a show is also known by its Show/Season/Episode tags (the same test LibraryFromMac uses). Anything
    // REM  else — home video, subscriptions, untagged — keeps the 16:9 frame.
    fileprivate func shelfKind(_ file: CachedFile) -> String? {
        let info = file.info
        if info?.mediaKind == "Movie" || info?.mediaKind == "Music Video" { return info?.mediaKind }
        if info?.mediaKind == "TV Show" || info?.show != nil || info?.season != nil || info?.episode != nil { return "TV Show" }
        return nil
    }
}
