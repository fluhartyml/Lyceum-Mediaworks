//
//  ContentProvider.swift
//  Mediaworks Top Shelf
//
//  The row above Mediaworks' icon on the Apple TV home screen: New Today, and Continue Watching with a progress bar on each title.
//
// REM  AMBER A-042, his yes 2026-11-13 ("yes add both"). This extension is its own small program: it can't reach the
// REM  Mac or the app's settings, so it only reads what the app left in the App Group's shared folder
// REM  (group.com.lyceum.mediaworks/TopShelf: feed.json + one picture per title) — written by the app's TopShelfFeed.swift.
// REM  Nothing in the folder (never played, or nothing stopped partway) → no row; tvOS shows the app's own Top Shelf image.
// REM  Selecting a title opens Mediaworks on it; Play on the remote opens it playing. Both resume at the stop point.

import Foundation
import TVServices

/// One title — the same shape the app writes (TopShelfItem in TopShelfFeed.swift; keep the two alike).
struct ShelfItem: Codable {
    var path: String
    var title: String
    var seconds: Double
    var length: Double?
    var image: String?
    var kind: String?
}

/// The New Today row and its day (TopShelfToday in TopShelfFeed.swift).
struct ShelfToday: Codable {
    var day: String
    var items: [ShelfItem]
}

final class ContentProvider: TVTopShelfContentProvider {
    static let appGroup = "group.com.lyceum.mediaworks"

    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroup)?
                .appendingPathComponent("TopShelf", isDirectory: true) else {
            completionHandler(nil)
            return
        }
        func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
            (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        // Line 014: yesterday's list is not New Today, even if Mediaworks has not been opened since.
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now)
        let name = String(format: "%04d %02d %02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        let today = read(ShelfToday.self, "today.json").flatMap { $0.day == name ? $0.items : nil } ?? []
        let rows = [Self.row("New Today", today, folder), Self.row("Continue Watching", read([ShelfItem].self, "feed.json") ?? [], folder)]
            .compactMap { $0 }
        completionHandler(rows.isEmpty ? nil : TVTopShelfSectionedContent(sections: rows))
    }

    private static func row(_ title: String, _ feed: [ShelfItem], _ folder: URL) -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? {
        guard !feed.isEmpty else { return nil }
        let items = feed.map { entry -> TVTopShelfSectionedItem in
            let item = TVTopShelfSectionedItem(identifier: entry.path)
            item.title = entry.title
            // REM  HIS WORD 2026-12-10: posters for movies and shows, square for music videos, 16:9 for the rest. Apple's
            // REM  Top Shelf page: a row with mixed shapes scales every tile to the tallest one's height.
            switch entry.kind {
            case "Movie", "TV Show": item.imageShape = .poster
            case "Music Video": item.imageShape = .square
            default: item.imageShape = .hdtv
            }
            if let name = entry.image {
                let picture = folder.appendingPathComponent(name)
                item.setImageURL(picture, for: .screenScale1x)
                item.setImageURL(picture, for: .screenScale2x)
            }
            // REM  The progress bar: how far in the stop point is. Left off when the length isn't known.
            if let length = entry.length, length > 0, entry.seconds > 0 { item.playbackProgress = min(1, max(0, entry.seconds / length)) }
            if let open = Self.link(entry.path, play: false) { item.displayAction = TVTopShelfAction(url: open) }
            if let play = Self.link(entry.path, play: true) { item.playAction = TVTopShelfAction(url: play) }
            return item
        }
        let row = TVTopShelfItemCollection(items: items)
        row.title = title
        return row
    }

    /// mediaworks://open?path=…(&play=1) — read by the app's TopShelfFeed.path(from:).
    static func link(_ path: String, play: Bool) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mediaworks"
        parts.host = "open"
        parts.queryItems = [URLQueryItem(name: "path", value: path)] + (play ? [URLQueryItem(name: "play", value: "1")] : [])
        return parts.url
    }
}
