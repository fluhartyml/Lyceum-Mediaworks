//
//  FolderShown.swift
//  mediaworks
//
//  Line 049: "Show on Other Devices" — a folder turned off stays on the Mac and is left out on iPhone, iPad and Apple TV.
//
// REM  HIS NOTE, 2026-12-10 07:43: "how am i supposed to make some folders unavailable from the server?" Locked 11:03 as Claude
// REM  wrote it: on the Mac, "Show on Other Devices" in a folder's right-click menu, on by default; off hides that folder and
// REM  everything in it from iPhone, iPad and Apple TV; the Mac still shows it.
// REM  · THE SERVING MACS KEEP IT, the same way as his folder order (FolderOrder.swift): newest change wins, path by path, and
// REM    it goes to every device inside the library listing. Nothing is written into the media folders.
// REM  · THE DEVICE LEAVES IT OUT (MacLibrary.take): the listing every Mac reads stays whole, so the Mac still shows it. A folder
// REM    turned off also drops out of the device's playlists and Subscriptions days, so nothing inside it shows by another road.
//

import Foundation

nonisolated struct FolderShown: Codable, Sendable, Equatable {
    var shown: Bool
    var changed: Date
}

nonisolated enum FolderVisibility {
    /// The newer of each folder's settings. A tie goes the same way on every Mac: off wins.
    static func newest(_ a: [String: FolderShown], _ b: [String: FolderShown]) -> [String: FolderShown] {
        a.merging(b) { x, y in x.changed != y.changed ? (x.changed > y.changed ? x : y) : (x.shown ? y : x) }
    }

    /// The folders turned off.
    static func hidden(_ all: [String: FolderShown]?) -> Set<String> {
        Set((all ?? [:]).filter { !$0.value.shown }.keys)
    }

    /// True when `path` is a folder turned off, or inside one.
    static func isHidden(_ path: String, in hidden: Set<String>) -> Bool {
        guard !hidden.isEmpty else { return false }
        if hidden.contains(path) { return true }
        var parent = path
        while let slash = parent.lastIndex(of: "/") {
            parent = String(parent[..<slash])
            if hidden.contains(parent) { return true }
        }
        return false
    }

    /// The listing without the folders turned off.
    static func pruned(_ folder: CachedFolder, hidden: Set<String>, at path: String = "") -> CachedFolder {
        var folder = folder
        folder.folders = folder.folders.compactMap { sub in
            let subPath = path.isEmpty ? sub.name : path + "/" + sub.name
            return hidden.contains(subPath) ? nil : pruned(sub, hidden: hidden, at: subPath)
        }
        return folder
    }

    // REM  LINE 054 — his note 2026-12-10 07:43: "Is there a filter so it doesn’t like incompatible files." Locked: on iPhone, iPad and
    // REM  Apple TV, Library lists only video and audio; the Mac still shows every file. A folder holding only such files goes too;
    // REM  a folder with nothing in it at all stays, so a New Folder made on the phone is there to move things into.
    /// The listing with only video and audio files.
    static func onlyPlayable(_ folder: CachedFolder) -> CachedFolder {
        var folder = folder
        folder.files = folder.files.filter(\.isMedia)
        folder.folders = folder.folders.compactMap { sub in
            let kept = onlyPlayable(sub)
            return kept.files.isEmpty && kept.folders.isEmpty && sub.fileCount > 0 ? nil : kept
        }
        return folder
    }

    /// Settings after a folder was renamed or moved: its own and those inside it follow it.
    static func folderMoved(_ all: [String: FolderShown], from old: String, to new: String) -> [String: FolderShown] {
        var out = all
        for (path, setting) in all where path == old || path.hasPrefix(old + "/") {
            out[path] = nil
            out[new + path.dropFirst(old.count)] = setting
        }
        return out
    }
}

nonisolated extension LibrarySnapshot {
    /// What iPhone, iPad and Apple TV show: the folders turned off left out, and their files out of every list (line 049);
    /// only video and audio, so nothing that can't play is listed (line 054).
    func forOtherDevices() -> LibrarySnapshot {
        var copy = self
        copy.root = FolderVisibility.onlyPlayable(root)
        let hidden = FolderVisibility.hidden(shown)
        guard !hidden.isEmpty else { return copy }
        copy.root = FolderVisibility.pruned(copy.root, hidden: hidden)
        copy.playlists = playlists?.mapValues { $0.filter { !FolderVisibility.isHidden($0, in: hidden) } }
        if var feed = subscriptions {
            feed.days = feed.days.compactMap { day in
                var day = day
                day.paths = day.paths.filter { !FolderVisibility.isHidden($0, in: hidden) }
                return day.paths.isEmpty ? nil : day
            }
            copy.subscriptions = feed
        }
        return copy
    }
}

#if os(macOS)
/// The settings this Mac keeps: its own changes, and the newest it has heard from the other servers.
@MainActor
final class FolderShownStore {
    static let shared = FolderShownStore()
    private static var url: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "FolderShown.json") }

    private(set) var all: [String: FolderShown]

    private init() {
        all = (try? Data(contentsOf: Self.url)).flatMap { try? JSONDecoder().decode([String: FolderShown].self, from: $0) } ?? [:]
    }

    /// Takes in settings from anywhere; true when something was newer than what was here.
    @discardableResult
    func take(_ settings: [String: FolderShown]) -> Bool {
        replace(FolderVisibility.newest(all, settings))
    }

    @discardableResult
    func replace(_ settings: [String: FolderShown]) -> Bool {
        guard settings != all else { return false }
        all = settings
        try? JSONEncoder().encode(settings).write(to: Self.url, options: .atomic)
        return true
    }
}
#endif
