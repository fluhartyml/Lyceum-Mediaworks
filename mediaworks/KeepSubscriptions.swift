//
//  KeepSubscriptions.swift
//  mediaworks
//
//  How long a day stays in Subscriptions before its files go to the library's Trash.
//
// REM  AMBER 2026-12-08 LINE 020, his idea: "020 is a expiration time frame is set by the user like empty trash every thirty days". 1 Day,
// REM  1 Week, 1 Month or Forever, starting on Forever. Set on the Mac that holds the folder, since that Mac does the moving.
// REM  IT MOVES FILES BY ITSELF, so it is careful:
// REM  · Only files still in an expired day's list AND still in the subscriptions folder. Moved to another folder = safe.
// REM  · A file that is also in a day being kept stays. A list that is not a date never expires.
// REM  · Not while something plays or a check runs, and not until 10 minutes after the setting changed, so a slip can be put back.
// REM  · To the library's Trash for 30 days, unless this Mac is set to delete instantly (his lock on the line).
//

import Foundation

nonisolated enum KeepSubscriptions: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, forever
    static let key = "keepSubscriptions", changedKey = "keepSubscriptionsChanged"
    static let grace: TimeInterval = 10 * 60
    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: "1 Day"
        case .week: "1 Week"
        case .month: "1 Month"
        case .forever: "Forever"
        }
    }

    /// True once the whole time has passed since that day ended: with 1 Day, Monday's videos go when Wednesday starts.
    func isOver(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let step: (Calendar.Component, Int)
        switch self {
        case .day: step = (.day, 1)
        case .week: step = (.day, 7)
        case .month: step = (.month, 1)
        case .forever: return false
        }
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)),
              let limit = calendar.date(byAdding: step.0, value: step.1, to: end) else { return false }
        return now >= limit
    }

    static func current(_ defaults: UserDefaults = .standard) -> KeepSubscriptions {
        defaults.string(forKey: key).flatMap(KeepSubscriptions.init) ?? .forever
    }
}

nonisolated extension SubscriptionFolder {
    struct Expired: Equatable, Sendable {
        var files: [URL] = []
        /// The expired days' own playlists.
        var lists: [URL] = []
        /// The expired days' folders, to be taken away only if nothing is left in them.
        var folders: [URL] = []
    }

    static func expired(in folder: URL, library: URL, keep: KeepSubscriptions, now: Date = .now) -> Expired {
        guard keep != .forever else { return Expired() }
        func isOver(_ day: SubscriptionDay) -> Bool { day.date.map { keep.isOver($0, now: now) } ?? false }
        let days = days(in: folder, library: library)
        let kept = Set(days.filter { !isOver($0) }.flatMap(\.paths))
        let base = folder.standardizedFileURL.path + "/"
        var out = Expired(), seen = Set<String>()
        for path in days.filter(isOver).flatMap(\.paths) where !kept.contains(path) && seen.insert(path).inserted {
            let url = library.appending(path: path).standardizedFileURL
            if url.path.hasPrefix(base) { out.files.append(url) }
        }
        let lists = folder.appending(path: playlists, directoryHint: .isDirectory)
        for url in (try? FileManager.default.contentsOfDirectory(at: lists, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        where ["m3u", "m3u8"].contains(url.pathExtension.lowercased()) {
            var name = url.deletingPathExtension().lastPathComponent
            if name.hasSuffix(PodcastFolder.listSuffix) { name.removeLast(PodcastFolder.listSuffix.count) }
            if isOver(SubscriptionDay(name: name, paths: [])) { out.lists.append(url) }
        }
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        where (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true && isOver(SubscriptionDay(name: url.lastPathComponent, paths: [])) {
            out.folders.append(url)
        }
        return out
    }

    /// Takes away a day's folder if only Finder's own file is left in it.
    static func removeIfEmpty(_ folder: URL) {
        guard let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path), left.allSatisfy({ $0 == ".DS_Store" }) else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}

#if os(macOS)
import SwiftUI

extension SubscriptionKeeper {
    /// Puts expired days in the library's Trash. Called each time the library is read; does nothing when there is nothing to do.
    func tidy(library: LibraryStore?) async {
        let keep = KeepSubscriptions.current()
        let changed = UserDefaults.standard.object(forKey: KeepSubscriptions.changedKey) as? Date ?? .distantPast
        guard keep != .forever, Date.now.timeIntervalSince(changed) > KeepSubscriptions.grace, refreshing == nil, MorningRestart.busyWith == nil,
              let library, let root = library.root?.url, let folder = folder(in: root) else { return }
        let old = await Task.detached { SubscriptionFolder.expired(in: folder, library: root, keep: keep) }.value
        guard !old.files.isEmpty || !old.lists.isEmpty else { return }
        let instant = UserDefaults.standard.bool(forKey: "instantDelete")
        do {
            // The lists go only after every file did, so a day that could not go is still shown.
            if !old.files.isEmpty { try await FileOperations.trash(old.files, instant: instant, library: library) }
            if !old.lists.isEmpty { try await FileOperations.trash(old.lists, instant: instant, library: library, quiet: true) }
            await Task.detached { old.folders.forEach(SubscriptionFolder.removeIfEmpty) }.value
        } catch {
            library.report("Old subscriptions were not all removed: \(error.localizedDescription)")
        }
        await LibraryCatalog.shared.readSubscriptionsAgain()
    }
}

/// Settings → General → Subscriptions.
struct KeepSubscriptionsPicker: View {
    @AppStorage(KeepSubscriptions.key) private var keep: KeepSubscriptions = .forever
    @AppStorage("instantDelete") private var instantDelete = false

    var body: some View {
        Picker("Keep Subscriptions", selection: $keep) {
            ForEach(KeepSubscriptions.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: keep) { UserDefaults.standard.set(Date.now, forKey: KeepSubscriptions.changedKey) }
        .info("How long each day's videos and podcasts stay after that day ends. Then they go to the library's Trash for 30 days, or are deleted at once if Delete instantly is on.\n\nAnything you move to another folder stays. Nothing is removed while something is playing.")
        if keep != .forever {
            let old = (LibraryCatalog.shared.snapshot?.subscriptions?.days ?? []).filter { $0.date.map { keep.isOver($0) } ?? false }
            let files = old.reduce(0) { $0 + $1.paths.count }
            Text(files == 0 ? "Nothing is older than this now."
                 : "\(files) file\(files == 1 ? " is" : "s are") older than this and will \(instantDelete ? "be deleted for good" : "go to the library's Trash"), starting 10 minutes after you change this.")
                .foregroundStyle(.secondary)
        }
    }
}
#endif
