//
//  ContinueWatching.swift
//  mediaworks
//
//  Videos stopped partway on any of your devices, in a row at the top of the library.
//
// REM  AMBER 2026-12-08 LINE 015, locked by him with a change: only half-finished VIDEOS, from all devices ("leve out audio"), and
// REM  finished ones drop off by themselves. Recently Viewed stays separate: everything touched on that one device.
// REM  · WHICH VIDEOS: stopping points already sync, but one at a time, under a name made from the path, so a device can't ask iCloud
// REM    "what is there?". One more PlayPosition record, under a reserved name, holds the list — no new CloudKit schema to deploy.
// REM  · NOTHING IS LOST when two devices write at once: the lists are merged entry by entry, and each device puts back what is missing.
// REM  · A SCREENSAVER behind a song is not something he is watching, so it is never listed (PositionKeeper's `touch: false`).
//

import SwiftUI
import Observation
import UniformTypeIdentifiers

nonisolated struct ContinueEntry: Codable, Equatable, Sendable {
    var opened: Date
    /// Taken off the row by hand; back when it is played again.
    var removed: Date?
    var isListed: Bool { removed.map { opened > $0 } ?? true }
}

/// One card on the row (05.018): a video to resume, a next episode, or the music videos' one playlist card.
nonisolated struct ContinueCard: Equatable, Sendable {
    /// What plays.
    var path: String
    /// The list entries this card stands for: what Remove from Continue Watching takes off.
    var sources: [String]
    /// A show's next episode, from its beginning.
    var isNext = false
    /// The music videos' playlist, from `path` on; empty on any other card.
    var queue: [String] = []
    var isPlaylist: Bool { !queue.isEmpty }
}

nonisolated enum ContinueList {
    static let keep = 100

    // REM  Amber 05.018 LOCKED (Michael, Dec 13), the Apple TV's Continue Watching, as Apple's own TV app does it (Up Next):
    // REM  (1) a movie or episode watched into the end credits counts as finished and leaves the row; (2) for a show, leaving during the
    // REM  credits puts the next episode on the row from its beginning; (4) music videos are not listed one by one, their playlist is ONE
    // REM  card in the last position; (5) it resumes the video where you left off, then plays the rest in order. The files carry no
    // REM  chapter marks, so the credits are taken to begin 4% before the end, never less than 45 s nor more than 5 min before it.
    static func creditsLead(_ length: Double) -> Double { min(max(length * 0.04, 45), 300) }

    static func inCredits(seconds: Double, length: Double) -> Bool { length > 0 && seconds >= length - creditsLead(length) }

    static func isMusicVideo(_ file: CachedFile) -> Bool { file.info?.mediaKind?.lowercased().contains("music video") == true }

    /// The episode after this one: the same show in the same folder, by season and episode number (the folder's order when they are not numbered).
    static func nextEpisode(after path: String, in snapshot: LibrarySnapshot) -> String? {
        guard let show = snapshot.file(at: path)?.info?.show, !show.isEmpty else { return nil }
        let episodes = snapshot.siblings(of: path).compactMap { other -> (path: String, season: Int, episode: Int)? in
            guard let file = snapshot.file(at: other), file.isVideo, file.info?.show == show else { return nil }
            return (other, file.info?.season ?? 0, file.info?.episode ?? 0)
        }
        let ordered = episodes.allSatisfy { $0.episode > 0 } ? episodes.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) } : episodes
        guard let at = ordered.firstIndex(where: { $0.path == path }), at + 1 < ordered.count else { return nil }
        return ordered[at + 1].path
    }

    /// The cards to show: resumes and next episodes, the one stopped last first, then the music videos' playlist.
    static func cards(_ list: [String: ContinueEntry], in snapshot: LibrarySnapshot, played: (String) -> Bool = { _ in false },
                      place: (String) -> PlayPositions.Mark?) -> [ContinueCard] {
        var plain: [(card: ContinueCard, when: Date)] = []
        var music: [(path: String, when: Date)] = []
        for (path, entry) in list where entry.isListed {
            guard let file = snapshot.file(at: path), file.isVideo, file.isChecked else { continue }
            let mark = place(path)
            let seconds = mark?.seconds ?? 0
            let when = mark?.when ?? entry.opened
            let finished = inCredits(seconds: seconds, length: file.info?.length ?? 0) || (seconds == 0 && played(path))
            if isMusicVideo(file) {
                if seconds > 0, !finished { music.append((path, when)) }
            } else if seconds > 0, !finished {
                plain.append((ContinueCard(path: path, sources: [path]), when))
            } else if finished, let next = nextEpisode(after: path, in: snapshot), snapshot.file(at: next)?.isChecked == true,
                      (place(next)?.seconds ?? 0) == 0, !played(next) {
                plain.append((ContinueCard(path: next, sources: [path], isNext: true), when))
            }
        }
        var seen = Set<String>()
        var cards = plain.sorted { ($0.when, $0.card.path) > ($1.when, $1.card.path) }.map(\.card).filter { seen.insert($0.path).inserted }
        if let head = music.max(by: { ($0.when, $0.path) < ($1.when, $1.path) }) {
            let videos = snapshot.siblings(of: head.path).filter { other in snapshot.file(at: other).map { $0.isVideo && $0.isChecked && isMusicVideo($0) } == true }
            let rest = videos.firstIndex(of: head.path).map { Array(videos[$0...]) } ?? [head.path]
            cards.append(ContinueCard(path: head.path, sources: music.map(\.path), queue: rest))
        }
        return cards
    }

    static func merged(_ a: [String: ContinueEntry], _ b: [String: ContinueEntry]) -> [String: ContinueEntry] {
        let all = a.merging(b) { x, y in
            ContinueEntry(opened: max(x.opened, y.opened), removed: [x.removed, y.removed].compactMap { $0 }.max())
        }
        guard all.count > keep else { return all }
        return Dictionary(uniqueKeysWithValues: all.sorted { ($0.value.opened, $0.key) > ($1.value.opened, $1.key) }.prefix(keep).map { ($0.key, $0.value) })
    }

    /// The videos to show, the one stopped last first.
    static func paths(_ list: [String: ContinueEntry], in snapshot: LibrarySnapshot, played: (String) -> Bool = { _ in false },
                      place: (String) -> PlayPositions.Mark?) -> [String] {
        cards(list, in: snapshot, played: played, place: place).map(\.path)
    }
}

@MainActor
@Observable
final class ContinueWatching {
    static let shared = ContinueWatching()
    private static let key = "continueWatching"
    /// A "/" first and a NUL inside, so no library path can be it.
    private static let cloudKey = "/\u{0}continueWatching"

    private(set) var list: [String: ContinueEntry]
    /// Goes up when a stopping point changes.
    private var places = 0
    @ObservationIgnored private var sending: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode([String: ContinueEntry].self, from: data) {
            list = saved
        } else {
            // The first time: what this device already stopped partway.
            list = Dictionary(PlayPositions.shared.recent().filter { $0.seconds > 0 && Self.mayBeVideo($0.path) }
                .map { ($0.path, ContinueEntry(opened: $0.when)) }, uniquingKeysWith: { a, _ in a })
        }
    }

    private static func mayBeVideo(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .audio) != true
    }

    /// The videos to show from this library, the one stopped last first.
    func paths(in snapshot: LibrarySnapshot?) -> [String] {
        _ = places
        guard let snapshot else { return [] }
        return ContinueList.paths(list, in: snapshot, played: { PlayedMarks.shared.has($0) }) { PlayPositions.shared.place($0) }
    }

    /// The row's cards (05.018).
    func cards(in snapshot: LibrarySnapshot?) -> [ContinueCard] {
        _ = places
        guard let snapshot else { return [] }
        return ContinueList.cards(list, in: snapshot, played: { PlayedMarks.shared.has($0) }) { PlayPositions.shared.place($0) }
    }

    /// Off the row on every device, whatever the card stands for.
    func remove(_ card: ContinueCard) {
        change(Dictionary(card.sources.compactMap { path in list[path].map { (path, ContinueEntry(opened: $0.opened, removed: .now)) } }, uniquingKeysWith: { a, _ in a }))
    }

    /// A player loaded this library file.
    func opened(_ path: String) {
        guard Self.mayBeVideo(path) else { return }
        change([path: ContinueEntry(opened: .now, removed: list[path]?.removed)])
    }

    /// Off the row on every device. The file and its stopping point stay.
    func remove(_ path: String) {
        guard let entry = list[path] else { return }
        change([path: ContinueEntry(opened: entry.opened, removed: .now)])
    }

    /// A file moved or renamed keeps its place on the row.
    func moved(from old: String, to new: String) {
        guard let entry = list[old] else { return }
        change([new: entry, old: ContinueEntry(opened: entry.opened, removed: .now)])
    }

    func placesChanged() { places += 1 }

    private func change(_ entries: [String: ContinueEntry]) {
        list = ContinueList.merged(list, entries)
        save()
        sending?.cancel()
        sending = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { await sync() }
        }
    }

    private func save() { if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: Self.key) } }

    /// Takes in the other devices' list and their stopping points, and adds what iCloud does not have.
    func sync() async {
        guard let cloud = await PositionCloud.fetchText(Self.cloudKey) else { return }   // iCloud could not be asked
        let theirs = cloud.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: ContinueEntry].self, from: $0) } ?? [:]
        let all = ContinueList.merged(list, theirs)
        if all != list { list = all; save() }
        if all != theirs, let data = try? JSONEncoder().encode(all) { await PositionCloud.storeText(Self.cloudKey, String(decoding: data, as: UTF8.self)) }
        if await PlayPositions.shared.sync(all.filter(\.value.isListed).map(\.key)) { places += 1 }
    }
}

/// The row: a picture, the title, how far in, and the time left. One press plays from there.
struct ContinueWatchingRow: View {
    let snapshot: LibrarySnapshot?
    let play: (_ path: String, _ queue: [String]) -> Void

    // REM  PICTURE TWICE AS BIG, TEXT AS IS — his ask 2026-12-12 on the living room Apple TV: "why is it blurry? and can the
    // REM  text stay as is but the image be 2x?" The cards are twice as wide (was 380 / 200); the font is unchanged.
    #if os(tvOS)
    private let width: CGFloat = 760, gap: CGFloat = 48
    #else
    private let width: CGFloat = 400, gap: CGFloat = 14
    #endif

    var body: some View {
        let cards = ContinueWatching.shared.cards(in: snapshot)
        let paths = cards.map(\.path)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: gap) {
                ForEach(cards, id: \.path) { item in
                    let path = item.path
                    if let file = snapshot?.file(at: path) {
                        Button { play(path, item.isPlaylist ? item.queue : paths) } label: { card(file, item: item, at: PlayPositions.shared.place(path)?.seconds ?? 0) }
                            #if os(tvOS)
                            .buttonStyle(.card)
                            #else
                            .buttonStyle(.plain)
                            #endif
                            .accessibleContextMenu {
                                Button { ContinueWatching.shared.remove(item) } label: { Label("Remove from Continue Watching", systemImage: "minus.circle") }
                            }
                            .accessibilityIdentifier("continueWatching")
                    }
                }
            }
            .padding(.vertical, gap / 2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func card(_ file: CachedFile, item: ContinueCard, at seconds: Double) -> some View {
        let path = item.path
        let length = file.info?.length ?? 0
        let left = length > seconds ? timeLeft(length - seconds) : "Stopped at \(PlayPositions.clock(seconds))"
        return VStack(alignment: .leading, spacing: 8) {
            Color.secondary.opacity(0.15)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { SharpPicture(path: path, icon: file.info?.thumbnail) }
                .clipShape(.rect(cornerRadius: 10))
            if length > seconds { ProgressView(value: seconds, total: length).accessibilityHidden(true) }
            Text(item.isPlaylist ? "Music Videos" : file.info?.title ?? (file.name as NSString).deletingPathExtension).lineLimit(2).multilineTextAlignment(.leading)
            Text(item.isPlaylist ? "\(item.queue.count) videos · \(left)" : item.isNext ? "Next Episode · \(left)" : left).foregroundStyle(.secondary).lineLimit(1)
        }
        .font(.lyceumBody)
        #if os(tvOS)
        .padding(16)
        #endif
        .frame(width: width, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

}

/// The card's picture: the cache's small icon at once, then the full-size one from the Mac holding the file.
// REM  It was blurry because the card stretched the cache's 96 px icon (his catch, 2026-12-12). Same source as the
// REM  Subscriptions posters (SubscriptionArt in SubscriptionsView.swift): the file's own picture, or a frame from it.
// Also the video preview in front of each file in a folder (LibraryFromMac.swift, CachedFileRow).
struct SharpPicture: View {
    let path: String
    let icon: Data?
    @State private var full: Data?

    var body: some View {
        Group {
            if let image { image.resizable().scaledToFit() } else { Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary) }
        }
        .task(id: path) { full = await SubscriptionArt.load(path) }
    }

    private var image: Image? {
        guard let data = full ?? icon else { return nil }
        #if os(macOS)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return UIImage(data: data).map { Image(uiImage: $0) }
        #endif
    }
}
