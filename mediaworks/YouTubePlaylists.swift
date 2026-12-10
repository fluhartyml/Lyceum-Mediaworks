//
//  YouTubePlaylists.swift
//  mediaworks
//
//  Line 055: you choose where each YouTube playlist goes.
//
// REM  HIS DESIGN, 2026-12-10 10:51: "user can map out which playlists on youtube like linux raspberry pi and home lab can be mapped
// REM  to the daily subscriptions folder or the homelab folder in mediaworks". LOCKED 10:53.
// REM  HIS RULE, 12:49 (via Grok): "not to make it rigid because i add a playlist named [a new one] you wouldn't know about it but
// REM  groks script would download it automatically" — so a playlist nobody chose for is AUTOMATIC, and only Don't Download stops one.
// REM  HIS ANSWERS, 13:54–13:59 (via Grok, word for word): the files live inside the Subscriptions folder ("If you concur then yes");
// REM  Daily Subscriptions is one more destination, because in Tangerine GrooveWire folders ARE playlists — "copy the idea or
// REM  function from tgw and not the code verbatum". GrooveWire's idea, kept here: a playlist is a shared folder, the videos are
// REM  the files, and you pick the folder a playlist fills. No GrooveWire code is used.
// REM  MEDIAWORKS STILL DOWNLOADS NOTHING HERE. The tool on the serving Mac writes the list of playlists and reads the map; this
// REM  file only reads the list and rewrites the ONE map line you change, keeping every other line and comment as it was.
// REM  THE FILES, in <Subscriptions folder>/.youtube-playlists/ (a dot folder, so the library never lists it, like .refresh-requests):
// REM    youtube-playlists.txt   one playlist a line: ID<TAB>title. Titles repeat, so the ID is the key. Written by the tool.
// REM    playlist-map.txt        "ID | name | destination", # lines are comments. destination = a folder (relative to the library),
// REM                            AUTO, NONE or SUBSCRIPTIONS. A playlist with no line is AUTO.
//

import Foundation

/// One of your YouTube playlists, as the tool listed it.
nonisolated struct YouTubePlaylist: Hashable, Sendable, Identifiable {
    var id: String
    var title: String
}

/// Where one playlist's videos go.
nonisolated enum PlaylistDestination: Hashable, Sendable {
    /// The tool picks the best-matching folder. Also what a playlist with no map line gets.
    case automatic
    /// Not downloaded.
    case dontDownload
    /// Into the day's list under Subscriptions.
    case subscriptions
    /// Into this library folder (a path inside the library).
    case folder(String)

    static let automaticWord = "AUTO", noneWord = "NONE", subscriptionsWord = "SUBSCRIPTIONS"

    /// The word the map file holds.
    var word: String {
        switch self {
        case .automatic: Self.automaticWord
        case .dontDownload: Self.noneWord
        case .subscriptions: Self.subscriptionsWord
        case .folder(let path): path
        }
    }

    init(word: String) {
        switch word.trimmingCharacters(in: .whitespaces) {
        case "", Self.automaticWord: self = .automatic
        case Self.noneWord: self = .dontDownload
        case Self.subscriptionsWord: self = .subscriptions
        case let path: self = .folder(path)
        }
    }

    /// What the picker shows.
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .dontDownload: "Don't Download"
        case .subscriptions: "Daily Subscriptions"
        case .folder(let path): path
        }
    }
}

/// Reading the two files and changing one map line — plain functions on text, so tests can run them.
nonisolated enum YouTubePlaylistFiles {
    static let folder = ".youtube-playlists"
    static let listFile = "youtube-playlists.txt"
    static let mapFile = "playlist-map.txt"
    static let separator = " | "

    /// The playlists in the tool's list, in its order; a line without a tab or an ID is skipped, a repeated ID kept once.
    static func playlists(_ text: String) -> [YouTubePlaylist] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.hasPrefix("\u{FEFF}") ? raw.dropFirst() : raw[...]
            guard let tab = line.firstIndex(of: "\t") else { return nil }
            let id = line[..<tab].trimmingCharacters(in: .whitespaces)
            let title = line[line.index(after: tab)...].trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty, !id.hasPrefix("#"), seen.insert(id).inserted else { return nil }
            return YouTubePlaylist(id: id, title: title.isEmpty ? id : title)
        }
    }

    /// One map line taken apart; nil for a comment, a blank line or a line in another shape.
    static func mapLine(_ raw: Substring) -> (id: String, destination: PlaylistDestination)? {
        let line = raw.hasPrefix("\u{FEFF}") ? raw.dropFirst() : raw
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        // The name in the middle may hold a "|" of its own, so the ID is the first part and the destination the last.
        let parts = trimmed.components(separatedBy: "|")
        guard parts.count >= 3 else { return nil }
        let id = parts[0].trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { return nil }
        return (id, PlaylistDestination(word: parts[parts.count - 1]))
    }

    /// Each playlist the map names, with its destination. A later line for the same ID wins, as the tool reads it.
    static func destinations(_ mapText: String) -> [String: PlaylistDestination] {
        var found: [String: PlaylistDestination] = [:]
        for raw in mapText.split(separator: "\n", omittingEmptySubsequences: false) {
            if let entry = mapLine(raw) { found[entry.id] = entry.destination }
        }
        return found
    }

    /// The map with one playlist's destination changed. Every other line, comment and blank stays exactly as it was.
    /// Its own lines get the new destination; with none, Automatic writes nothing (no line already means Automatic)
    /// and anything else adds one line at the end.
    static func setting(_ destination: PlaylistDestination, for playlist: YouTubePlaylist, in mapText: String) -> String {
        var lines = mapText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var changed = false
        for index in lines.indices {
            guard let entry = mapLine(lines[index][...]), entry.id == playlist.id else { continue }
            // Keep the line's own ID and name as written; only the last part changes.
            let line = lines[index]
            guard let bar = line.lastIndex(of: "|") else { continue }
            let ending = line.hasSuffix("\r") ? "\r" : ""
            lines[index] = line[..<bar].trimmingCharacters(in: .whitespaces) + separator + destination.word + ending
            changed = true
        }
        if changed { return lines.joined(separator: "\n") }
        if destination == .automatic { return mapText }
        // A "|" in a title would split it; the tool keys on the ID, so the name is only for people reading the file.
        let name = playlist.title.replacingOccurrences(of: "|", with: "/")
        let line = playlist.id + separator + name + separator + destination.word
        if mapText.isEmpty { return line + "\n" }
        return mapText.hasSuffix("\n") ? mapText + line + "\n" : mapText + "\n" + line + "\n"
    }
}

#if os(macOS)
import SwiftUI

/// Settings → General on the serving Mac, under Subscriptions: one picker per YouTube playlist.
struct YouTubePlaylistsSection: View {
    @Environment(LibraryStore.self) private var library
    @State private var keeper = SubscriptionKeeper.shared
    @State private var playlists: [YouTubePlaylist] = []
    @State private var chosen: [String: PlaylistDestination] = [:]
    @State private var folders: [String] = []
    @State private var listMissing = false
    @State private var problem: String?

    private var filesFolder: URL? {
        keeper.folder(in: library.root?.url)?.appending(path: YouTubePlaylistFiles.folder, directoryHint: .isDirectory)
    }

    var body: some View {
        if keeper.path != nil {
            Section {
                Text("Choose where each playlist's new videos go.")
                    .info("Where each of your YouTube playlists goes. Automatic lets the tool that downloads your subscriptions pick the best-matching folder; a playlist you make later shows up here on its own and starts as Automatic. Don't Download leaves it on YouTube. Daily Subscriptions puts its new videos in the day's list under Subscriptions.\n\nYour choice is saved to playlist-map.txt in the .youtube-playlists folder inside your Subscriptions folder, and that tool does the downloading. Mediaworks downloads no videos itself.")
                if listMissing {
                    Text("No playlist list yet. The tool that downloads your subscriptions writes it to the .youtube-playlists folder inside your Subscriptions folder.")
                        .foregroundStyle(.secondary)
                } else {
                    let repeated = Dictionary(grouping: playlists, by: \.title).filter { $0.value.count > 1 }
                    ForEach(playlists) { playlist in
                        Picker(selection: binding(playlist)) {
                            Text(PlaylistDestination.automatic.title).tag(PlaylistDestination.automatic)
                            Text(PlaylistDestination.dontDownload.title).tag(PlaylistDestination.dontDownload)
                            Text(PlaylistDestination.subscriptions.title).tag(PlaylistDestination.subscriptions)
                            Divider()
                            ForEach(choices(for: playlist), id: \.self) { path in
                                Text(path).tag(PlaylistDestination.folder(path))
                            }
                        } label: {
                            if repeated[playlist.title] != nil {
                                // The same title twice: the ID tells them apart.
                                VStack(alignment: .leading) {
                                    Text(playlist.title)
                                    Text(playlist.id).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            } else {
                                Text(playlist.title)
                            }
                        }
                    }
                }
                if let problem { Text(problem).foregroundStyle(.secondary) }
            } header: {
                Text("YouTube Playlists").font(.lyceumHeadline)
            }
            .task(id: keeper.path) { await read() }
        }
    }

    private func binding(_ playlist: YouTubePlaylist) -> Binding<PlaylistDestination> {
        Binding {
            chosen[playlist.id] ?? .automatic
        } set: { destination in
            save(destination, for: playlist)
        }
    }

    /// The library's top folders, plus the playlist's own folder when the map names one deeper or gone.
    private func choices(for playlist: YouTubePlaylist) -> [String] {
        if case .folder(let path)? = chosen[playlist.id], !folders.contains(path) { return folders + [path] }
        return folders
    }

    private func read() async {
        guard let filesFolder, let root = library.root?.url else { return }
        let subscriptions = keeper.path
        let result = await Task.detached { () -> (list: String?, map: String, folders: [String]) in
            let list = try? String(contentsOf: filesFolder.appending(path: YouTubePlaylistFiles.listFile), encoding: .utf8)
            let map = (try? String(contentsOf: filesFolder.appending(path: YouTubePlaylistFiles.mapFile), encoding: .utf8)) ?? ""
            let tops = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                                     options: .skipsHiddenFiles)) ?? []
            let folders = tops.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map(\.lastPathComponent)
                .filter { $0 != subscriptions }   // Daily Subscriptions already stands for that folder
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return (list, map, folders)
        }.value
        listMissing = result.list == nil
        playlists = YouTubePlaylistFiles.playlists(result.list ?? "")
        chosen = YouTubePlaylistFiles.destinations(result.map)
        folders = result.folders
    }

    /// Reads the map again right before writing, so a line the tool or Grok changed meanwhile is kept, then changes one line.
    private func save(_ destination: PlaylistDestination, for playlist: YouTubePlaylist) {
        guard let filesFolder else { return }
        let map = filesFolder.appending(path: YouTubePlaylistFiles.mapFile)
        do {
            let before = FileManager.default.fileExists(atPath: map.path) ? try String(contentsOf: map, encoding: .utf8) : ""
            let after = YouTubePlaylistFiles.setting(destination, for: playlist, in: before)
            if after != before { try after.write(to: map, atomically: true, encoding: .utf8) }
            chosen = YouTubePlaylistFiles.destinations(after)
            problem = nil
        } catch {
            problem = "“\(playlist.title)” could not be saved: \(error.localizedDescription)"
        }
    }
}
#endif
