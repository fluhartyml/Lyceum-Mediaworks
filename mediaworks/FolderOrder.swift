//
//  FolderOrder.swift
//  mediaworks
//
//  Your own order for a folder, the same on every device.
//
// REM  AMBER 2026-12-08 LINE 012, his words: "for me manipulating folders is what i should only use." His own order was kept on one
// REM  Mac (ManualOrder). Now the serving Macs keep it, and it goes to every device inside the library listing.
// REM  · THE NEWEST CHANGE WINS, folder by folder, so two servers need no master to agree.
// REM  · THE LISTING ITSELF IS PUT IN ORDER, so Play All, Next and every list follow it with no code of their own.
// REM  · Files not placed yet (new arrivals) go at the end, by name. Nothing is ever written into the media folders.
//

import Foundation

nonisolated struct FolderOrder: Codable, Sendable, Equatable {
    /// Folders and files, in order. Empty = back to name order.
    var names: [String]
    var changed: Date
}

nonisolated enum FolderOrders {
    /// The newer of each folder's orders. A tie goes the same way on every Mac.
    static func newest(_ a: [String: FolderOrder], _ b: [String: FolderOrder]) -> [String: FolderOrder] {
        a.merging(b) { x, y in
            x.changed != y.changed ? (x.changed > y.changed ? x : y) : (x.names.lexicographicallyPrecedes(y.names) ? x : y)
        }
    }

    private static func sorted<T>(_ items: [T], _ names: [String], _ name: (T) -> String) -> [T] {
        let rank = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let placed = items.filter { rank[name($0)] != nil }.sorted { rank[name($0)]! < rank[name($1)]! }
        let rest = items.filter { rank[name($0)] == nil }.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        return placed + rest
    }

    static func sorted(_ folder: CachedFolder, by names: [String]) -> CachedFolder {
        var folder = folder
        folder.folders = sorted(folder.folders, names) { $0.name }
        folder.files = sorted(folder.files, names) { $0.name }
        return folder
    }

    /// The whole listing, each folder that has an order put in it.
    static func applied(_ orders: [String: FolderOrder], to folder: CachedFolder, at path: String = "") -> CachedFolder {
        guard !orders.isEmpty else { return folder }
        var folder = folder
        folder.folders = folder.folders.map { applied(orders, to: $0, at: path.isEmpty ? $0.name : path + "/" + $0.name) }
        if let names = orders[path]?.names, !names.isEmpty { folder = sorted(folder, by: names) }
        return folder
    }

    /// The folder's full order after its files (or its folders) were put in the order `moved`. The Mac lets folders and files
    /// mix; only the places the moved kind held change hands, so a mix made there is kept.
    static func placing(_ moved: [String], in folder: CachedFolder, was names: [String]) -> [String] {
        let shown = folder.folders.map(\.name) + folder.files.map(\.name), present = Set(shown), known = Set(names)
        var all = names.filter(present.contains)
        all += shown.filter { !known.contains($0) }
        let set = Set(moved)
        var next = moved.makeIterator()
        return all.map { set.contains($0) ? next.next() ?? $0 : $0 }
    }

    /// Orders after a folder was renamed or moved: its own, those inside it, and its place in its parent.
    static func folderMoved(_ orders: [String: FolderOrder], from old: String, to new: String, now: Date = .now) -> [String: FolderOrder] {
        var out = orders
        for (path, order) in orders where path == old || path.hasPrefix(old + "/") {
            out[path] = nil
            out[new + path.dropFirst(old.count)] = FolderOrder(names: order.names, changed: now)
        }
        return itemRenamed(out, from: old, to: new, now: now)
    }

    /// A renamed item keeps its place.
    static func itemRenamed(_ orders: [String: FolderOrder], from old: String, to new: String, now: Date = .now) -> [String: FolderOrder] {
        let parent = (old as NSString).deletingLastPathComponent
        guard parent == (new as NSString).deletingLastPathComponent, var order = orders[parent],
              let i = order.names.firstIndex(of: (old as NSString).lastPathComponent) else { return orders }
        order.names[i] = (new as NSString).lastPathComponent
        order.changed = now
        var out = orders
        out[parent] = order
        return out
    }
}

nonisolated extension LibrarySnapshot {
    /// This copy with one folder's order changed.
    func ordering(_ path: String, _ order: FolderOrder) -> LibrarySnapshot {
        var copy = self
        copy.orders = FolderOrders.newest(copy.orders ?? [:], [path: order])
        guard copy.orders?[path] == order else { return copy }
        func edit(_ folder: CachedFolder, _ parts: ArraySlice<String>) -> CachedFolder {
            guard let first = parts.first else { return FolderOrders.sorted(folder, by: order.names) }
            var folder = folder
            folder.folders = folder.folders.map { $0.name == first ? edit($0, parts.dropFirst()) : $0 }
            return folder
        }
        copy.root = edit(copy.root, path.split(separator: "/").map(String.init)[...])
        return copy
    }
}

#if os(macOS)
/// The orders this Mac keeps: its own changes, and the newest it has heard from the other servers.
@MainActor
final class FolderOrderStore {
    static let shared = FolderOrderStore()
    private static var url: URL { LibraryCache.fileURL.deletingLastPathComponent().appending(path: "FolderOrders.json") }

    private(set) var all: [String: FolderOrder]

    private init() {
        all = (try? Data(contentsOf: Self.url)).flatMap { try? JSONDecoder().decode([String: FolderOrder].self, from: $0) } ?? [:]
    }

    /// Takes in orders from anywhere; true when something was newer than what was here.
    @discardableResult
    func take(_ orders: [String: FolderOrder]) -> Bool {
        replace(FolderOrders.newest(all, orders))
    }

    @discardableResult
    func replace(_ orders: [String: FolderOrder]) -> Bool {
        guard orders != all else { return false }
        all = orders
        try? JSONEncoder().encode(orders).write(to: Self.url, options: .atomic)
        return true
    }
}
#endif
