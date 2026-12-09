//
//  SiriShortcuts.swift
//  mediaworks
//
//  Line 026, Siri and Shortcuts: ask for a video or a playlist by voice, or use one in a shortcut.
//

import AppIntents
import SwiftUI

// REM  LINE 026 — "Siri and Shortcuts. Ask for a video or a playlist by voice, or use one in a shortcut." Locked 2026 DEC 08,
// REM  last on the sheet by his word (Dec 5). APPLE'S OWN WAY, NOT OURS — his line 013: "apple Human Interface Guidelines
// REM  superceed me so does NO CUSTOM new code for something apple alread provides". So this is App Intents: two intents,
// REM  two entities and an App Shortcuts provider. Siri, Spotlight and the Shortcuts app all read them; nothing here draws.
// REM  WHERE THE NAMES COME FROM: the library list this device already saved (LibraryCache.load()), the same one the app
// REM  opens with, so Siri can find a title or playlist while Mediaworks is closed.
// REM  HOW IT PLAYS: the intent opens Mediaworks and leaves the pick in SiriPick. Each device hands it to the player it
// REM  already uses for a Spotlight or Top Shelf pick (Mac: ContentView, iPhone/iPad: PhoneHome, Apple TV: TVHome), which
// REM  waits for the library if it is not loaded yet. One route per device, no second player.

/// A title or playlist asked for through Siri or Shortcuts, waiting for this device's player.
@MainActor
@Observable
final class SiriPick {
    static let shared = SiriPick()

    struct Request: Equatable {
        let id = UUID()
        /// The file to start with, relative to the library.
        let path: String
        /// What plays after it, in order; empty means the rest of its folder.
        let queue: [String]
    }

    var request: Request?

    #if DEBUG
    // Tests only: "-siriPickForTests <path>" hands in a pick the way Siri would (the simulator has no Siri).
    private init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-siriPickForTests"), args.indices.contains(i + 1) { request = .init(path: args[i + 1], queue: []) }
    }
    #else
    private init() {}
    #endif
}

/// The names Siri and Shortcuts can offer, read from this device's saved library list.
nonisolated enum SiriLibrary {
    static func snapshot() -> LibrarySnapshot? { source() }
    /// Where the list comes from — this device's saved copy; tests hand in their own.
    nonisolated(unsafe) static var source: () -> LibrarySnapshot? = { LibraryCache.load() }

    /// Every media file, as library-relative paths.
    static func allMedia(_ snapshot: LibrarySnapshot) -> [String] {
        func walk(_ folder: CachedFolder, _ at: String) -> [String] {
            folder.files.filter(\.isMedia).map { at + $0.name } + folder.folders.flatMap { walk($0, at + $0.name + "/") }
        }
        return walk(snapshot.root, "")
    }

    /// A file's name as people say it: no folder, no extension.
    static func title(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// The playlists people made — Thumbs Up and the watchlists are playlists too, so they are offered as well.
    static func playlists(_ snapshot: LibrarySnapshot) -> [String: [String]] {
        (snapshot.playlists ?? [:]).filter { !$0.value.isEmpty }
    }
}

// MARK: Entities

nonisolated struct MediaEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Video or Song"
    static let defaultQuery = MediaQuery()

    /// The path relative to the library — the one name every device knows a file by.
    var id: String

    var displayRepresentation: DisplayRepresentation {
        let folder = (id as NSString).deletingLastPathComponent
        return DisplayRepresentation(title: "\(SiriLibrary.title(id))", subtitle: folder.isEmpty ? nil : "\(folder)")
    }
}

nonisolated struct MediaQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [MediaEntity] {
        guard let snapshot = SiriLibrary.snapshot() else { return [] }
        return identifiers.filter { snapshot.file(at: $0) != nil }.map(MediaEntity.init)
    }

    func entities(matching string: String) async throws -> [MediaEntity] {
        guard let snapshot = SiriLibrary.snapshot() else { return [] }
        let words = string.split(separator: " ").map(String.init)
        return SiriLibrary.allMedia(snapshot)
            .filter { path in words.allSatisfy { SiriLibrary.title(path).localizedStandardContains($0) } }
            .prefix(100).map(MediaEntity.init)
    }

    /// The list Shortcuts shows to pick from: everything, by name.
    func suggestedEntities() async throws -> [MediaEntity] {
        guard let snapshot = SiriLibrary.snapshot() else { return [] }
        return SiriLibrary.allMedia(snapshot)
            .sorted { SiriLibrary.title($0).localizedStandardCompare(SiriLibrary.title($1)) == .orderedAscending }
            .map(MediaEntity.init)
    }
}

nonisolated struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()

    /// The playlist's name, as it shows in the library.
    var id: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

nonisolated struct PlaylistQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PlaylistEntity] {
        guard let snapshot = SiriLibrary.snapshot() else { return [] }
        let lists = SiriLibrary.playlists(snapshot)
        return identifiers.filter { lists[$0] != nil }.map(PlaylistEntity.init)
    }

    func entities(matching string: String) async throws -> [PlaylistEntity] {
        try await suggestedEntities().filter { $0.id.localizedStandardContains(string) }
    }

    /// Also the names Siri listens for in "Play <playlist> in Mediaworks".
    func suggestedEntities() async throws -> [PlaylistEntity] {
        guard let snapshot = SiriLibrary.snapshot() else { return [] }
        return SiriLibrary.playlists(snapshot).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(PlaylistEntity.init)
    }
}

// MARK: Intents

struct PlayMediaIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Media"
    static let description = IntentDescription("Plays a video or song from your Mediaworks library, from where you left off, then the rest of its folder.")
    // It plays on screen, so Mediaworks opens.
    static let openAppWhenRun = true

    @Parameter(title: "Video or Song")
    var media: MediaEntity

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$media)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        SiriPick.shared.request = .init(path: media.id, queue: [])
        return .result()
    }
}

struct PlayPlaylistIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Playlist"
    static let description = IntentDescription("Plays one of your Mediaworks playlists from the top, with your Shuffle setting.")
    static let openAppWhenRun = true

    @Parameter(title: "Playlist")
    var playlist: PlaylistEntity

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$playlist)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let snapshot = SiriLibrary.snapshot(),
              let paths = SiriLibrary.playlists(snapshot)[playlist.id]?.filter({ snapshot.file(at: $0) != nil }),
              let first = paths.first else {
            throw $playlist.needsValueError("That playlist is empty, or none of its files can be found. Which playlist?")
        }
        SiriPick.shared.request = .init(path: first, queue: paths)
        return .result()
    }
}

// MARK: Siri phrases

struct MediaworksShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayPlaylistIntent(),
                    phrases: ["Play \(\.$playlist) in \(.applicationName)",
                              "Play my \(\.$playlist) playlist in \(.applicationName)",
                              "Play a playlist in \(.applicationName)"],
                    shortTitle: "Play Playlist",
                    systemImageName: "music.note.list")
        AppShortcut(intent: PlayMediaIntent(),
                    phrases: ["Play a video in \(.applicationName)",
                              "Play something in \(.applicationName)"],
                    shortTitle: "Play Media",
                    systemImageName: "play.rectangle")
    }

    /// Tells Siri the playlist names changed, so "Play <name> in Mediaworks" hears the new ones.
    static func libraryChanged() { updateAppShortcutParameters() }
}
