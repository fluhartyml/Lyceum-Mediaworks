//
//  Podcasts.swift
//  mediaworks
//
//  Podcasts inside Subscriptions: the shows you follow, and new episodes in the same day folders as the videos.
//
// REM  AMBER 2026-12-08 LINE 004, locked by him: "The Subscriptions module holds every source: YouTube channels, podcast feeds, and
// REM  any future source. Podcasts is one kind of source inside Subscriptions, not its own module."
// REM  · MEDIAWORKS DOWNLOADS THESE ITSELF, from the show's own public feed. (YouTube stays with the other tool — Subscriptions.swift.)
// REM  · ONLY THE MAC HOLDING THE SUBSCRIPTIONS FOLDER downloads. Every device can search, add and remove; it asks that Mac.
// REM  · THE DAY IS THE DAY DOWNLOADED (line 005): <folder>/YYYY MM DD/<Show - Episode>, listed in Playlists/YYYY MM DD Podcasts.m3u.
// REM    A list of its own, so Mediaworks and the other tool never write the same file. SubscriptionFolder.days joins the two.
// REM  · ADDING A SHOW brings its newest episode only, then each new one. Episodes already fetched never come again, even if deleted.
// REM  · REMOVING A SHOW keeps the episodes already downloaded.
//

import Foundation

/// One podcast you follow.
nonisolated struct PodcastShow: Codable, Hashable, Sendable, Identifiable {
    var title: String
    var author: String?
    /// The show's public feed.
    var feed: URL
    var id: URL { feed }

    /// `url` over https — Apple's networking refuses plain http, and nearly every show answers on both. Nil when it is no web address.
    static func secure(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true), parts.host?.isEmpty == false,
              let scheme = parts.scheme?.lowercased(), ["http", "https", "feed"].contains(scheme) else { return nil }
        if scheme != "https" { parts.scheme = "https"; if parts.port == 80 { parts.port = nil } }
        return parts.url
    }
}

/// One episode in a show's feed.
nonisolated struct PodcastEpisode: Hashable, Sendable {
    var id: String
    var title: String
    var media: URL
    var type: String?
    var published: Date?

    /// The file's extension, from its address, or from the type the feed gives.
    var fileExtension: String {
        let known: Set<String> = ["mp3", "m4a", "aac", "wav", "mp4", "m4v", "mov"]
        let own = media.pathExtension.lowercased()
        if known.contains(own) { return own }
        let type = type?.lowercased() ?? ""
        if type.hasPrefix("video/") { return "mp4" }
        return type.contains("m4a") || type.contains("mp4") || type.contains("aac") ? "m4a" : "mp3"
    }

    /// A video episode (MP4, M4V, MOV), not sound only.
    var isVideo: Bool { ["mp4", "m4v", "mov"].contains(fileExtension) }
}

/// Whether a show is video or sound only — his ask 2026-12-12: "how can i tell if these podcasts are audio only?", then
/// "yes add the audio and video labels". Apple's directory doesn't say, so the show's own feed is read and its newest
/// episode decides. Nil when the feed can't be read or lists no episodes.
nonisolated enum PodcastKind {
    static func isVideo(_ feed: URL) async -> Bool? {
        var request = URLRequest(url: feed)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let episodes = PodcastFeedReader.read(data)?.episodes, let first = episodes.first else { return nil }
        // A feed lists newest first; a dated episode later than the first one wins.
        let newest = episodes.max { ($0.published ?? .distantPast) < ($1.published ?? .distantPast) }
        return (newest?.published == nil ? first : newest ?? first).isVideo
    }
}

/// Reads a podcast feed (RSS) with Apple's own XMLParser.
nonisolated final class PodcastFeedReader: NSObject, XMLParserDelegate {
    private(set) var title = ""
    private(set) var episodes: [PodcastEpisode] = []
    private var path: [String] = []
    private var text = ""
    private var item: (title: String, guid: String, date: String, media: URL?, type: String?)?

    /// Nil when the data is not a podcast feed.
    static func read(_ data: Data) -> (title: String, episodes: [PodcastEpisode])? {
        let reader = PodcastFeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), !reader.title.isEmpty else { return nil }
        return (reader.title, reader.episodes)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        path.append(name)
        text = ""
        if name == "item" { item = ("", "", "", nil, nil) }
        if name == "enclosure", item != nil, let address = attributes["url"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: address).flatMap(PodcastShow.secure) {
            item?.media = url
            item?.type = attributes["type"]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { text += String(decoding: data, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last
        switch (parent, name) {
        case ("channel", "title"): title = value
        case ("item", "title"): item?.title = value
        case ("item", "guid"): item?.guid = value
        case ("item", "pubDate"): item?.date = value
        case (_, "item"):
            if let item, let media = item.media {
                episodes.append(PodcastEpisode(id: item.guid.isEmpty ? media.absoluteString : item.guid,
                                               title: item.title.isEmpty ? "Episode" : item.title,
                                               media: media, type: item.type, published: Self.date(item.date)))
            }
            item = nil
        default: break
        }
        path.removeLast()
        text = ""
    }

    static func date(_ words: String) -> Date? {
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z"] {
            reader.dateFormat = format
            if let date = reader.date(from: words) { return date }
        }
        return nil
    }
}

/// Finding a show by name, in Apple's podcast directory.
nonisolated enum PodcastSearch {
    private struct Answer: Decodable {
        struct Show: Decodable { var collectionName: String?; var artistName: String?; var feedUrl: String? }
        var results: [Show]
    }

    static func shows(in data: Data) throws -> [PodcastShow] {
        var seen = Set<URL>()
        return try JSONDecoder().decode(Answer.self, from: data).results.compactMap { show in
            guard let title = show.collectionName, let feed = show.feedUrl.flatMap({ URL(string: $0) }).flatMap(PodcastShow.secure),
                  seen.insert(feed).inserted else { return nil }
            return PodcastShow(title: title, author: show.artistName, feed: feed)
        }
    }

    static func find(_ words: String) async throws -> [PodcastShow] {
        var address = URLComponents(string: "https://itunes.apple.com/search")!
        address.queryItems = [URLQueryItem(name: "media", value: "podcast"), URLQueryItem(name: "country", value: "US"),
                              URLQueryItem(name: "limit", value: "25"), URLQueryItem(name: "term", value: words)]
        let (data, response) = try await URLSession.shared.data(from: address.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try shows(in: data)
    }
}

/// Putting an episode in the subscriptions folder — plain functions, so tests can run them on a folder of their own.
nonisolated enum PodcastFolder {
    /// Ends a day list's name when the list is Mediaworks' own: "2026 12 08 Podcasts.m3u".
    static let listSuffix = " Podcasts"

    static func dayName(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d %02d %02d", c.year!, c.month!, c.day!)
    }

    /// "Show - Episode", safe as a file name on any drive.
    static func fileName(show: String, episode: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?*\"<>|").union(.newlines).union(.controlCharacters)
        var name = "\(show) - \(episode)".components(separatedBy: bad).joined(separator: " ")
            .split(separator: " ").joined(separator: " ")
        while name.hasPrefix(".") { name.removeFirst() }
        while name.utf8.count > 200 { name.removeLast() }
        return name.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }

    /// The episodes to fetch, oldest first: the newest one of a show just added, then everything not seen.
    static func wanted(_ episodes: [PodcastEpisode], seen: Set<String>, isNew: Bool) -> [PodcastEpisode] {
        // A feed lists newest first; an episode with no date keeps its place in the feed.
        let oldestFirst = episodes.enumerated().sorted { a, b in
            if let x = a.element.published, let y = b.element.published, x != y { return x < y }
            return a.offset > b.offset
        }.map(\.element)
        var taken = seen
        return (isNew ? Array(oldestFirst.suffix(1)) : oldestFirst).filter { taken.insert($0.id).inserted }
    }

    /// Moves a finished download into its day, and adds it to that day's list. The library never sees half a file.
    static func keep(_ download: URL, show: String, episode: PodcastEpisode, in folder: URL, on date: Date) throws {
        let files = FileManager.default
        let day = dayName(date), stem = fileName(show: show, episode: episode.title), ext = episode.fileExtension
        let dayFolder = folder.appending(path: day, directoryHint: .isDirectory)
        let lists = folder.appending(path: SubscriptionFolder.playlists, directoryHint: .isDirectory)
        try files.createDirectory(at: dayFolder, withIntermediateDirectories: true)
        try files.createDirectory(at: lists, withIntermediateDirectories: true)
        // Two different episodes can share a title ("Trailer"); neither replaces the other.
        var name = "\(stem).\(ext)", n = 2
        while files.fileExists(atPath: dayFolder.appending(path: name).path) { name = "\(stem) \(n).\(ext)"; n += 1 }
        let part = dayFolder.appending(path: ".\(UUID().uuidString).part"), file = dayFolder.appending(path: name)
        do {
            try files.moveItem(at: download, to: part)
            // A download is private to this account; the library's files are readable like any other.
            try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: part.path)
            try files.moveItem(at: part, to: file)
            let list = lists.appending(path: "\(day)\(listSuffix).m3u")
            let old = files.fileExists(atPath: list.path) ? try String(contentsOf: list, encoding: .utf8) : "#EXTM3U\n"
            let time = episode.published.map { "\(SubscriptionFolder.publishedMark)\($0.formatted(.iso8601))\n" } ?? ""
            try (old + time + "../\(day)/\(name)\n").write(to: list, atomically: true, encoding: .utf8)
        } catch {
            // Not listed means not shown: take back our own copy, so the next check can fetch it again.
            try? files.removeItem(at: part)
            try? files.removeItem(at: file)
            throw error
        }
    }
}

#if os(macOS)
import Observation

/// The shows this Mac downloads, and the check under way. Only the Mac holding the subscriptions folder uses it.
@MainActor
@Observable
final class PodcastKeeper {
    static let shared = PodcastKeeper()

    private struct Saved: Codable {
        var shows: [PodcastShow] = []
        /// The episodes already fetched or passed over, by show.
        var seen: [URL: Set<String>] = [:]
        /// Just added: only the newest episode is wanted.
        var new: Set<URL> = []
        var checked: Date?
        var result: String?
    }
    private var saved: Saved
    private(set) var checking: Date?
    /// A show was added, or a check asked for, while one was running: go round once more.
    @ObservationIgnored private var again = false
    private static let file = URL.applicationSupportDirectory.appending(path: "Lyceum/Podcasts.json")
    private static let between: TimeInterval = 60 * 60

    var shows: [PodcastShow] { saved.shows }
    var result: String? { saved.result }

    private init() {
        saved = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: Self.file, options: .atomic) }
    }

    func add(_ show: PodcastShow, folder: URL?) {
        guard let feed = PodcastShow.secure(show.feed), !saved.shows.contains(where: { $0.feed == feed }) else { return }
        saved.shows.append(PodcastShow(title: show.title, author: show.author, feed: feed))
        saved.new.insert(feed)
        saved.shows.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        save()
        check(folder: folder)
    }

    /// Stops following it. Its episodes stay; what was fetched is remembered, so adding it again repeats nothing.
    func remove(_ feed: URL) {
        saved.shows.removeAll { $0.feed == feed }
        if saved.shows.isEmpty { saved.result = nil }
        save()
    }

    /// Once an hour while Mediaworks is open.
    func checkIfDue(folder: URL?) {
        if let last = saved.checked, Date.now.timeIntervalSince(last) < Self.between, last <= .now { return }
        check(folder: folder)
    }

    func check(folder: URL?) {
        guard let folder, !saved.shows.isEmpty else { return }
        guard checking == nil else { again = true; return }
        checking = .now
        Task {
            repeat { again = false; await run(folder) } while again && !saved.shows.isEmpty
            // The new list is read before the check is called done, as with the videos.
            await LibraryCatalog.shared.readSubscriptionsAgain()
            checking = nil
            LibraryCatalog.shared.republishSubscriptions()
        }
    }

    private func run(_ folder: URL) async {
        var came = 0, failed: [String] = []
        for show in saved.shows {
            do {
                came += try await fetch(show, into: folder)
            } catch {
                failed.append(show.title)
            }
        }
        saved.checked = .now
        saved.result = Self.words(came: came, failed: failed, at: .now)
        save()
    }

    static func words(came: Int, failed: [String], at date: Date) -> String {
        let count = came == 0 ? "No new podcast episodes" : came == 1 ? "1 new podcast episode" : "\(came.formatted()) new podcast episodes"
        let trouble = failed.isEmpty ? "" : " Could not finish \(failed.formatted(.list(type: .and))); the next check tries again."
        return "\(count). Checked \(date.formatted(date: .abbreviated, time: .shortened)).\(trouble)"
    }

    private func fetch(_ show: PodcastShow, into folder: URL) async throws -> Int {
        var request = URLRequest(url: show.feed)
        request.cachePolicy = .reloadRevalidatingCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        guard let feed = await Task.detached(operation: { PodcastFeedReader.read(data) }).value else { throw URLError(.cannotParseResponse) }
        let isNew = saved.new.contains(show.feed)
        let wanted = PodcastFolder.wanted(feed.episodes, seen: saved.seen[show.feed] ?? [], isNew: isNew)
        if isNew {
            // The older episodes are passed over, for good.
            saved.seen[show.feed, default: []].formUnion(Set(feed.episodes.map(\.id)).subtracting(wanted.map(\.id)))
            saved.new.remove(show.feed)
            save()
        }
        var came = 0
        var problem: (any Error)?
        for episode in wanted {
            // Removed while its episodes were still coming.
            guard saved.shows.contains(where: { $0.feed == show.feed }) else { break }
            do {
                let (file, response) = try await URLSession.shared.download(from: episode.media)
                defer { try? FileManager.default.removeItem(at: file) }
                let http = response as? HTTPURLResponse
                guard http?.statusCode == 200, http?.mimeType?.hasPrefix("text/") != true else { throw URLError(.badServerResponse) }
                try await Task.detached { try PodcastFolder.keep(file, show: show.title, episode: episode, in: folder, on: .now) }.value
                saved.seen[show.feed, default: []].insert(episode.id)
                save()
                came += 1
            } catch {
                problem = error
            }
        }
        if came == 0, let problem { throw problem }
        return came
    }
}
#endif
