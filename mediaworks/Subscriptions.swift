//
//  Subscriptions.swift
//  mediaworks
//
//  The subscriptions folder: new videos another tool puts in the library, as one playlist per day — and Refresh.
//
// REM  HIS WORDS, 2026-12-07 (to Grok, relayed in the 1540 note): "i would like to watch them through media works" · "the newly
// REM  downloaded videos would need to be saved in a playlist so i can watch the plylist and delete the videos manually after
// REM  playing" · "wonder if we could add a refresh trigger in the media works app".
// REM  MEDIAWORKS DOWNLOADS NO VIDEOS HERE (podcasts it does fetch itself — Podcasts.swift, line 004). Another tool on the serving Mac fills the folder. Mediaworks reads what is there, and
// REM  Refresh only leaves a small request file for that tool. The folder is chosen in Settings, never built in.
// REM  THE FOLDER'S LAYOUT:
// REM    <folder>/YYYY MM DD/<Channel - Title>  the videos, one folder per day since 2026-12-07 (it was one per channel)
// REM    <folder>/Playlists/YYYY MM DD.m3u      one list per day, paths relative to Playlists ("../YYYY MM DD/<video>")
// REM  The days come from the playlists, never from the folders, so any folder layout works.
// REM  A DAY'S ORDER (line 006, 2026-12-08, "oldest first newest last"): the tool writes its list newest first, so it is turned round
// REM  here. A line "#PUBLISHED:2026-12-08T11:00:00Z" before a file gives its exact time; when every file has one, the times decide.
// REM    <folder>/.refresh-requests/            a file put here asks for a refresh; the tool removes it when done
// REM    <folder>/.refresh-status               one line the tool writes when a refresh ends
// REM  NOTHING HERE DELETES BY ITSELF: a video goes only when someone presses Delete, and then to the 30-day Lyceum Trash.
//

import Foundation

/// One day's new videos.
nonisolated struct SubscriptionDay: Codable, Hashable, Sendable, Identifiable {
    /// The playlist file's name without its extension — "2026 12 07".
    var name: String
    /// The videos still there, as library paths — oldest first (see SubscriptionFeed.oldestFirst).
    var paths: [String]
    var id: String { name }

    /// The day the name stands for; nil when it is not a date.
    var date: Date? {
        let parts = name.split(separator: " ").map(String.init)
        guard parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        let wanted = DateComponents(year: y, month: m, day: d)
        let calendar = Calendar(identifier: .gregorian)
        guard wanted.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: wanted)
    }

    /// What people see — "Monday, December 7, 2026", or the file's own name.
    var title: String { date?.formatted(date: .complete, time: .omitted) ?? name }

    /// The same, short enough for a page title on the smallest iPhone — "Mon, Dec 7, 2026".
    var shortTitle: String { date?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()) ?? name }

    /// Newest day first; lists that are not dates after them, by name.
    static func newestFirst(_ a: SubscriptionDay, _ b: SubscriptionDay) -> Bool {
        switch (a.date, b.date) {
        case let (x?, y?): x > y
        case (_?, nil): true
        case (nil, _?): false
        case (nil, nil): a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// What a serving Mac tells every device about its subscriptions folder.
nonisolated struct SubscriptionFeed: Codable, Hashable, Sendable {
    /// Newest first; a day with no videos left is not listed.
    var days: [SubscriptionDay]
    /// The last line the downloading tool wrote.
    var status: String?
    /// When the refresh still running was asked for.
    var refreshing: Date?
    /// False when the folder has nowhere to leave a request.
    var canRefresh: Bool
    /// Why the last refresh could not be asked for, or that it is overdue.
    var problem: String?
    /// The server holding the folder, when it is not the Mac that sent this listing.
    var host: String?
    /// The podcasts followed (Podcasts.swift); nil from a Mac older than them.
    var podcasts: [PodcastShow]?
    /// How the last podcast check went, in words.
    var podcastResult: String?
    /// True when each day's paths run oldest first; nil from a Mac before line 006, whose days run newest first.
    var oldestFirst: Bool?

    /// Every file in every day, each once.
    var allPaths: [String] { Array(Set(days.flatMap(\.paths))).sorted() }

    /// A day's files in the order asked for.
    func paths(_ day: SubscriptionDay, newestFirst: Bool) -> [String] {
        // A list that is not a day has no published order; it stays as it was written.
        guard day.date != nil else { return day.paths }
        return (oldestFirst == true) == newestFirst ? day.paths.reversed() : day.paths
    }

    // REM  SAID PLAINLY (052) — Grok's 0758 note, 2026-12-08, approved by him: "Show plainly when it's done and how many new videos
    // REM  came in (or 'No new videos')." The screen used to show the tool's own line, "2026-12-07 16:24 CT - done - 2 new".
    /// The tool's last line in words. A line in any other shape is shown as it is.
    var result: String? {
        guard let status, !status.isEmpty else { return nil }
        guard let line = status.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})\b.*? - (done|problem)\b.*? - (\d+) new/),
              let count = Int(line.7),
              // The clock time on the Mac that checked, shown as written.
              let when = Calendar(identifier: .gregorian).date(from: DateComponents(
                year: Int(line.1), month: Int(line.2), day: Int(line.3), hour: Int(line.4), minute: Int(line.5)))
        else { return "Last check: \(status)" }
        let came = count == 0 ? "No new videos" : count == 1 ? "1 new video" : "\(count.formatted()) new videos"
        let time = when.formatted(date: .abbreviated, time: .shortened)
        return line.6 == "done" ? "\(came). Checked \(time)."
                                : "The last check had a problem. \(came). Checked \(time)."
    }

    /// This feed without one file — what a Delete shows at once.
    func removing(_ path: String) -> SubscriptionFeed {
        var copy = self
        copy.days = days.compactMap { day in
            var day = day
            day.paths.removeAll { $0 == path }
            return day.paths.isEmpty ? nil : day
        }
        return copy
    }
}

/// Reading the folder — plain functions on a folder, so tests can run them on one of their own.
nonisolated enum SubscriptionFolder {
    static let playlists = "Playlists"
    static let requests = ".refresh-requests"
    static let statusFile = ".refresh-status"

    /// The day playlists, newest first. Entries whose file is gone, or that point outside the library, are left out.
    static func days(in folder: URL, library: URL) -> [SubscriptionDay] {
        let lists = folder.appending(path: playlists, directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: lists, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        var days: [String: [Entry]] = [:]
        // By name, so a day's videos come before its podcasts: "2026 12 08.m3u", then "2026 12 08 Podcasts.m3u".
        let named = files.filter { ["m3u", "m3u8"].contains($0.pathExtension.lowercased()) }
            .map { (name: $0.deletingPathExtension().lastPathComponent, file: $0) }.sorted { $0.name < $1.name }
        for (name, file) in named {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var day = name
            if name.hasSuffix(PodcastFolder.listSuffix) {
                let start = String(name.dropLast(PodcastFolder.listSuffix.count))
                if SubscriptionDay(name: start, paths: []).date != nil { day = start }
            }
            let known = days[day] ?? []
            var found = entries(text, from: lists, library: library)
            // The tool's own day list runs newest first; Mediaworks' podcast list is written as episodes arrive, oldest first.
            if name == day, SubscriptionDay(name: day, paths: []).date != nil { found.reverse() }
            days[day] = known + found.filter { new in !known.contains { $0.path == new.path } }
        }
        return days.filter { !$0.value.isEmpty }.map { name, entries in
            let isDay = SubscriptionDay(name: name, paths: []).date != nil
            let timed = isDay && entries.allSatisfy { $0.published != nil }
            let order = timed ? entries.enumerated().sorted { ($0.element.published!, $0.offset) < ($1.element.published!, $1.offset) }.map(\.element) : entries
            return SubscriptionDay(name: name, paths: order.map(\.path))
        }
        .sorted(by: SubscriptionDay.newestFirst)
    }

    struct Entry: Equatable, Sendable {
        var path: String
        var published: Date?
    }
    static let publishedMark = "#PUBLISHED:"

    /// A playlist's lines as library paths, each once, with the time published when the list gives it.
    static func entries(_ text: String, from lists: URL, library: URL) -> [Entry] {
        let base = library.standardizedFileURL.path + "/"
        var seen = Set<String>()
        var published: Date?
        return text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(publishedMark) {
                published = try? Date(line.dropFirst(publishedMark.count).trimmingCharacters(in: .whitespaces), strategy: .iso8601)
                return nil
            }
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("\u{FEFF}#") else { return nil }
            defer { published = nil }
            let url = (line.hasPrefix("/") ? URL(fileURLWithPath: line) : lists.appending(path: line)).standardizedFileURL
            guard url.path.hasPrefix(base), FileManager.default.fileExists(atPath: url.path) else { return nil }
            let path = String(url.path.dropFirst(base.count))
            return seen.insert(path).inserted ? Entry(path: path, published: published) : nil
        }
    }

    /// The tool's last line and when it was written — a new refresh changes one or the other.
    struct Status: Equatable, Sendable {
        var line: String?
        var written: Date?
    }

    static func status(in folder: URL) -> Status {
        // REM  A fresh URL each time: a URL remembers the dates it has read, and an old date would hide the change.
        let path = folder.appending(path: statusFile).path
        let line = (try? String(contentsOfFile: path, encoding: .utf8))?
            .split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: .whitespaces) }
        let written = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        return Status(line: line, written: written)
    }

    static func canRefresh(_ folder: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.appending(path: requests).path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// A request is waiting or being worked on.
    static func isAsked(_ folder: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: requests).path)) ?? []
        return names.contains { !$0.hasPrefix(".") }
    }

    /// Leaves the request file — the one thing Refresh does.
    static func ask(_ folder: URL) throws {
        let name = "mediaworks-\(UUID().uuidString)"
        try Data().write(to: folder.appending(path: requests, directoryHint: .isDirectory).appending(path: name))
    }
}

#if os(macOS)
import SwiftUI
import Observation
import UniformTypeIdentifiers

/// The serving Mac's side: which folder it is, and the refresh under way.
@MainActor
@Observable
final class SubscriptionKeeper {
    static let shared = SubscriptionKeeper()

    /// The folder, as a path inside the library — it must be inside, or no device could play from it.
    private(set) var path: String? {
        didSet { UserDefaults.standard.set(path, forKey: "subscriptionsFolder") }
    }
    private(set) var refreshing: Date?
    private(set) var problem: String?
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// The tool may first have to finish a run already going, so this is long.
    private static let overdue: TimeInterval = 2 * 60 * 60

    private init() { path = UserDefaults.standard.string(forKey: "subscriptionsFolder") }

    func folder(in library: URL?) -> URL? {
        guard let library, let path else { return nil }
        return library.appending(path: path, directoryHint: .isDirectory)
    }

    /// Uses `url`, or says why it cannot.
    func choose(_ url: URL, library: URL?) -> String? {
        guard let library else { return "Choose the library folder first." }
        let base = library.standardizedFileURL.path + "/", chosen = url.standardizedFileURL.path
        guard chosen.hasPrefix(base), chosen.count > base.count else {
            return "“\(url.lastPathComponent)” is not inside the library folder, so your devices could not play from it."
        }
        stopWatching()
        path = String(chosen.dropFirst(base.count))
        return nil
    }

    func forget() { stopWatching(); path = nil }

    private func stopWatching() { watch?.cancel(); watch = nil; refreshing = nil; problem = nil }

    /// What the devices are told; nil when no folder is chosen.
    func feed(_ days: [SubscriptionDay], library: URL?) -> SubscriptionFeed? {
        guard let folder = folder(in: library) else { return nil }
        let podcasts = PodcastKeeper.shared
        return SubscriptionFeed(days: days, status: SubscriptionFolder.status(in: folder).line, refreshing: refreshing ?? podcasts.checking,
                                canRefresh: SubscriptionFolder.canRefresh(folder) || !podcasts.shows.isEmpty, problem: problem,
                                podcasts: podcasts.shows, podcastResult: podcasts.result, oldestFirst: true)
    }

    /// Asks the downloading tool for a refresh. A second press while one runs changes nothing.
    func refresh(library: URL?) {
        guard let folder = folder(in: library) else { return }
        let podcasts = PodcastKeeper.shared
        podcasts.check(folder: folder)
        // With podcasts and no other tool, the podcast check is the whole job.
        guard refreshing == nil, SubscriptionFolder.canRefresh(folder) || podcasts.shows.isEmpty else {
            LibraryCatalog.shared.republishSubscriptions()
            return
        }
        let before = SubscriptionFolder.status(in: folder)
        do {
            try SubscriptionFolder.ask(folder)
            problem = nil
            follow(folder, from: before)
        } catch {
            problem = "The check could not be asked for: \(error.localizedDescription)"
        }
        LibraryCatalog.shared.republishSubscriptions()
    }

    /// Mediaworks was reopened while a request was still waiting: follow it again.
    func resume(library: URL?) {
        guard refreshing == nil, problem == nil, let folder = folder(in: library), SubscriptionFolder.isAsked(folder) else { return }
        follow(folder, from: SubscriptionFolder.status(in: folder))
    }

    /// Looks every 5 seconds until the tool writes a new status, then reads the library again.
    private func follow(_ folder: URL, from before: SubscriptionFolder.Status) {
        let asked = Date.now
        refreshing = asked
        watch?.cancel()
        watch = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                let now = await Task.detached { SubscriptionFolder.status(in: folder) }.value
                guard !Task.isCancelled else { return }
                if now != before, now.line != nil {
                    // REM  Read the new playlists BEFORE saying it is done, so "done" never shows with the old list.
                    await LibraryCatalog.shared.readSubscriptionsAgain()
                    guard !Task.isCancelled else { return }
                    refreshing = nil
                    watch = nil
                    LibraryCatalog.shared.republishSubscriptions()
                    return
                }
                if Date.now.timeIntervalSince(asked) > Self.overdue {
                    refreshing = nil
                    watch = nil
                    problem = "The last check has not answered. Look at the tool that downloads your subscriptions."
                    LibraryCatalog.shared.republishSubscriptions()
                    return
                }
            }
        }
    }
}

/// Settings → General, on a Mac with its own library.
struct SubscriptionsSettingsSection: View {
    @Environment(LibraryStore.self) private var library
    @State private var keeper = SubscriptionKeeper.shared
    @State private var choosing = false
    @State private var problem: String?

    var body: some View {
        Section {
            LabeledContent("Subscriptions folder") {
                Text(keeper.path ?? "None chosen").textSelection(.enabled).multilineTextAlignment(.trailing)
            }
            HStack {
                Button(keeper.path == nil ? "Choose Subscriptions Folder…" : "Change Subscriptions Folder…") { choosing = true }
                if keeper.path != nil {
                    Button("Stop Using It") { keeper.forget(); LibraryCatalog.shared.subscriptionsFolderChanged() }
                }
            }
            .controlSize(.large)
            .disabled(library.root == nil)
            .info("A folder inside your library that another tool fills with new videos. Its Playlists folder holds one .m3u list per day, and every device shows those days under Subscriptions, newest first.\n\nCheck for New Videos leaves a request file in the folder's .refresh-requests folder for that tool. Mediaworks downloads no videos itself.\n\nPodcasts you add under Subscriptions are downloaded by this Mac into the same folder, once an hour while Mediaworks is open.\n\nStop Using It only hides Subscriptions; nothing in the folder is touched.")
            if let problem { Text(problem).foregroundStyle(.secondary) }
            if keeper.path != nil {
                KeepSubscriptionsPicker()
                RemoveWatchedPicker()      // line 047
            }
        } header: {
            Text("Subscriptions").font(.lyceumHeadline)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            problem = keeper.choose(url, library: library.root?.url)
            if problem == nil { LibraryCatalog.shared.subscriptionsFolderChanged() }
        }
    }
}
#endif
