//
//  RemoveWatched.swift
//  mediaworks
//
//  Watched videos in Subscriptions go to the library's Trash once they have been watched for so many days.
//
// REM  AMBER 2026-12-10 LINE 047, locked by him. His TestFlight note 07:22: "Should a remove watched subscriptions after so many
// REM  days be here? AHIG complyant with no custom code." Claude's call (agreed): Apple's standard Picker in Settings, "Remove
// REM  Watched Videos" — Never (the default), After 1 Day, After 7 Days, After 30 Days. Removed videos go to the Lyceum Trash for
// REM  30 days, "so nothing is gone for good" — so this NEVER deletes at once, even when Delete instantly is on (the line's word).
// REM  THE CLOCK starts when the video was marked watched (PlayedMarks' own time, the same on every device through iCloud).
// REM  SET ON THE MAC THAT HOLDS THE FOLDER, beside Keep Subscriptions (line 020), since that Mac does the moving.
// REM  THE SAME CARE AS LINE 020 (KeepSubscriptions.swift): only files still in the Subscriptions folder (moved elsewhere = safe);
// REM  not while something plays or a check runs; not until 10 minutes after the setting changed, so a slip can be put back.
// REM  MARK AS UNWATCHED stops it: only a mark that still says watched counts.
//

import Foundation

nonisolated enum RemoveWatched: String, CaseIterable, Identifiable, Sendable {
    case never, day, week, month
    static let key = "removeWatched", changedKey = "removeWatchedChanged"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: "Never"
        case .day: "After 1 Day"
        case .week: "After 7 Days"
        case .month: "After 30 Days"
        }
    }

    var days: Int? {
        switch self {
        case .never: nil
        case .day: 1
        case .week: 7
        case .month: 30
        }
    }

    /// True once the whole time has passed since it was marked watched.
    func isOver(watchedAt: Date, now: Date = .now) -> Bool {
        guard let days else { return false }
        return now.timeIntervalSince(watchedAt) >= Double(days) * 86_400
    }

    static func current(_ defaults: UserDefaults = .standard) -> RemoveWatched {
        defaults.string(forKey: key).flatMap(RemoveWatched.init) ?? .never
    }
}

nonisolated extension SubscriptionFolder {
    /// The files in Subscriptions watched long enough ago to go. `watched` holds library paths and when each was marked watched.
    static func watchedToRemove(in folder: URL, library: URL, watched: [String: Date], rule: RemoveWatched, now: Date = .now) -> [URL] {
        guard rule != .never, !watched.isEmpty else { return [] }
        let base = folder.standardizedFileURL.path + "/"
        var out: [URL] = [], seen = Set<String>()
        for path in days(in: folder, library: library).flatMap(\.paths) where seen.insert(path).inserted {
            guard let when = watched[path], rule.isOver(watchedAt: when, now: now) else { continue }
            let url = library.appending(path: path).standardizedFileURL
            if url.path.hasPrefix(base) { out.append(url) }
        }
        return out
    }
}

#if os(macOS)
import SwiftUI

extension SubscriptionKeeper {
    /// Puts watched videos whose time is up in the library's Trash. Called each time the library is read.
    func removeWatched(library: LibraryStore?) async {
        let rule = RemoveWatched.current()
        let changed = UserDefaults.standard.object(forKey: RemoveWatched.changedKey) as? Date ?? .distantPast
        guard rule != .never, Date.now.timeIntervalSince(changed) > KeepSubscriptions.grace, refreshing == nil, MorningRestart.busyWith == nil,
              let library, let root = library.root?.url, let folder = folder(in: root) else { return }
        let paths = LibraryCatalog.shared.snapshot?.subscriptions?.allPaths ?? []
        await PlayedMarks.shared.sync(paths)      // a mark made on the TV or the phone counts here too
        let watched = PlayedMarks.shared.watchedTimes(paths)
        let old = await Task.detached { SubscriptionFolder.watchedToRemove(in: folder, library: root, watched: watched, rule: rule) }.value
        guard !old.isEmpty else { return }
        do {
            try await FileOperations.trash(old, instant: false, library: library)
        } catch {
            library.report("Watched videos were not all removed: \(error.localizedDescription)")
        }
        await LibraryCatalog.shared.readSubscriptionsAgain()
    }
}

/// Settings → General → Subscriptions, under Keep Subscriptions.
struct RemoveWatchedPicker: View {
    @AppStorage(RemoveWatched.key) private var rule: RemoveWatched = .never

    var body: some View {
        Picker("Remove Watched Videos", selection: $rule) {
            ForEach(RemoveWatched.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: rule) { UserDefaults.standard.set(Date.now, forKey: RemoveWatched.changedKey) }
        .info("How long a video stays in Subscriptions after it is marked watched, on any of your devices. Then it goes to the library's Trash for 30 days, so you can still put it back.\n\nMark as Unwatched keeps it. Anything you move to another folder stays. Nothing is removed while something is playing.")
        if rule != .never {
            let paths = LibraryCatalog.shared.snapshot?.subscriptions?.allPaths ?? []
            let due = PlayedMarks.shared.watchedTimes(paths).values.count { rule.isOver(watchedAt: $0) }
            Text(due == 0 ? "No watched video is that old now."
                 : "\(due) watched video\(due == 1 ? " is" : "s are") older than this and will go to the library's Trash, starting 10 minutes after you change this.")
                .foregroundStyle(.secondary)
        }
    }
}
#endif
