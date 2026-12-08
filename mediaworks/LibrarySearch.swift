//
//  LibrarySearch.swift
//  mediaworks
//
//  iPhone, iPad and Mac: the library's titles in the system's own search (Spotlight). A pick plays from where it was left.
//
// REM  AMBER 2026-12-08 LINE 016, locked by him with two changes: the iPad too, and picking a result plays it from where you stopped.
// REM  Audio is included. The Apple TV is not part of this (Core Spotlight has no search there).
// REM  · APPLE'S CORE SPOTLIGHT, nothing of ours: titles stay on the device, in the system's private index.
// REM  · ONLY CHANGES ARE SENT: a small file remembers what was indexed, so a library of thousands is not sent again every time.
// REM  · UNCHECKED files are left out, because they don't play (PL9).
//

#if os(iOS) || os(macOS)
import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

nonisolated struct SearchEntry: Sendable, Equatable {
    var path: String
    var title: String
    /// "Queen · A Night at the Opera", else the folder it is in.
    var detail: String
    var isVideo: Bool
    var length: Double?
    var picture: Data?

    /// Changes whenever what Spotlight shows would change. The same on every launch.
    var mark: String { "\(title)\u{1}\(detail)\u{1}\(isVideo)\u{1}\(Int(length ?? 0))\u{1}\(picture?.count ?? 0)" }

    static func all(in snapshot: LibrarySnapshot) -> [SearchEntry] {
        var out: [SearchEntry] = []
        func walk(_ folder: CachedFolder, _ path: String) {
            for file in folder.files where file.isMedia && file.isChecked {
                let info = file.info
                let words = [info?.artist ?? info?.show, info?.album].compactMap { $0 }.filter { !$0.isEmpty }
                out.append(SearchEntry(path: path.isEmpty ? file.name : path + "/" + file.name,
                                       title: info?.title ?? (file.name as NSString).deletingPathExtension,
                                       detail: words.isEmpty ? folder.name : words.joined(separator: " · "),
                                       isVideo: file.isVideo, length: info?.length, picture: info?.thumbnail))
            }
            for sub in folder.folders { walk(sub, path.isEmpty ? sub.name : path + "/" + sub.name) }
        }
        walk(snapshot.root, "")
        return out
    }

    /// What to send and what to take away, given what was sent before.
    static func changes(_ now: [SearchEntry], since sent: [String: String]) -> (add: [SearchEntry], remove: [String]) {
        let paths = Set(now.map(\.path))
        return (now.filter { sent[$0.path] != $0.mark }, sent.keys.filter { !paths.contains($0) }.sorted())
    }

    var item: CSSearchableItem {
        let a = CSSearchableItemAttributeSet(contentType: isVideo ? .movie : .audio)
        a.title = title
        a.displayName = title
        a.contentDescription = detail
        a.thumbnailData = picture
        if let length, length > 0 { a.duration = NSNumber(value: length) }
        let item = CSSearchableItem(uniqueIdentifier: path, domainIdentifier: "library", attributeSet: a)
        item.expirationDate = .distantFuture
        return item
    }
}

actor LibrarySearch {
    static let shared = LibrarySearch()
    private static let batch = 200
    private var last = Date.distantPast
    private var url: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "SearchIndex.json") }

    /// Brings the system's search up to date with this library — at most every five minutes.
    func update(_ snapshot: LibrarySnapshot) async {
        guard CSSearchableIndex.isIndexingAvailable(), Date.now.timeIntervalSince(last) > 300 else { return }
        last = .now
        var sent = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        var (add, remove) = SearchEntry.changes(SearchEntry.all(in: snapshot), since: sent)
        let index = CSSearchableIndex.default()
        do {
            if !remove.isEmpty {
                try await index.deleteSearchableItems(withIdentifiers: remove)
                for path in remove { sent[path] = nil }
            }
            while !add.isEmpty {
                let some = Array(add.prefix(Self.batch))
                add.removeFirst(some.count)
                try await index.indexSearchableItems(some.map(\.item))
                for entry in some { sent[entry.path] = entry.mark }
            }
        } catch {
            last = .distantPast   // tried again with the next listing
        }
        try? JSONEncoder().encode(sent).write(to: url, options: .atomic)
    }

    /// This device no longer shows a library from a Mac: nothing of it stays in search.
    func clear() async {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard (try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["library"])) != nil else { return }
        try? FileManager.default.removeItem(at: url)
        last = .distantPast
    }

    /// The library path behind a picked result.
    nonisolated static func path(from activity: NSUserActivity) -> String? {
        activity.activityType == CSSearchableItemActionType ? activity.userInfo?[CSSearchableItemActivityIdentifier] as? String : nil
    }
}
#endif
