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

    // REM  AMBER LINE 056 LOCKED: a TV episode belongs to a show by its Show tag, or by its TV Show kind or Season/Episode tags.
    static func isEpisode(_ file: CachedFile) -> Bool {
        guard file.isVideo, !isMusicVideo(file), let info = file.info else { return false }
        return info.show?.isEmpty == false || info.mediaKind == "TV Show" || info.season != nil || info.episode != nil
    }

    /// The show's episodes in the folder holding `path`, in order: by season and episode number, or the folder's order when
    /// they are not numbered (the same order nextEpisode uses). With a Show tag, only that show's episodes.
    static func showEpisodes(of path: String, in snapshot: LibrarySnapshot) -> [String] {
        guard let file = snapshot.file(at: path), isEpisode(file) else { return [] }
        let show = file.info?.show.flatMap { $0.isEmpty ? nil : $0 }
        let episodes = snapshot.siblings(of: path).compactMap { other -> (path: String, season: Int, episode: Int)? in
            guard let each = snapshot.file(at: other), isEpisode(each) else { return nil }
            if let show, each.info?.show != show { return nil }
            return (other, each.info?.season ?? 0, each.info?.episode ?? 0)
        }
        let ordered = episodes.allSatisfy { $0.episode > 0 } ? episodes.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) } : episodes
        return ordered.map(\.path)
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

    // REM  AMBER LINE 056 LOCKED: what plays on after a Continue Watching title — the same from the row and the tvOS Top Shelf.
    // REM  · MUSIC VIDEOS keep the playlist card's remaining queue, so the next music video follows.
    // REM  · TV EPISODES go on through the rest of that show, in order, starting at the one picked.
    // REM  LINE 056b: a subscription video goes on through its day; anything else through the rest of its own folder.
    // REM  · MOVIES AND THE REST used to keep the rest of Continue Watching queued after them, which jumped to an unrelated
    // REM    Top Shelf / Continue Watching title (his report Dec 23: a daily subscription video went on to a music video).
    func queue(for path: String, in snapshot: LibrarySnapshot?) -> [String] {
        Self.queue(for: path, cards: cards(in: snapshot), in: snapshot,
                           newestFirst: UserDefaults.standard.bool(forKey: SubscriptionOrder.key))
    }

    /// What plays on after `path`, from the Continue Watching row or the tvOS Top Shelf (lines 056 and 056b):
    /// music videos keep their playlist, TV episodes go on through the show, subscription videos through their day in the
    /// Subscriptions sort order, and any other video through the checked videos left in its own folder.
    static func queue(for path: String, cards: [ContinueCard], in snapshot: LibrarySnapshot?, newestFirst: Bool) -> [String] {
        guard let snapshot, let file = snapshot.file(at: path) else { return [path] }
        if let card = cards.first(where: { $0.isPlaylist && $0.queue.contains(path) }),
           let at = card.queue.firstIndex(of: path) {
            return Array(card.queue[at...])
        }
        if ContinueList.isMusicVideo(file) {
            let videos = snapshot.siblings(of: path).filter { other in snapshot.file(at: other).map { $0.isVideo && $0.isChecked && ContinueList.isMusicVideo($0) } == true }
            return videos.firstIndex(of: path).map { Array(videos[$0...]) } ?? [path]
        }
        let episodes = ContinueList.showEpisodes(of: path, in: snapshot)
        if let at = episodes.firstIndex(of: path) {
            let rest = episodes[at...].filter { snapshot.file(at: $0)?.isChecked ?? true }
            return rest.contains(path) ? rest : [path] + rest
        }
        // Line 056b: a subscription video goes on through its day, the whole day in the Subscriptions order as the day's
        // list plays it (PlayOrder starts at the video picked).
        if let feed = snapshot.subscriptions, let day = subscriptionDay(of: path, in: snapshot) {
            let day = feed.paths(day, newestFirst: newestFirst).filter { snapshot.file(at: $0).map { $0.isVideo && $0.isChecked } == true }
            return day.contains(path) ? day : [path]
        }
        // Line 056b: any other video goes on through the checked videos left in its own folder, never to other Continue
        // Watching titles.
        let folder = snapshot.siblings(of: path).filter { other in snapshot.file(at: other).map { $0.isVideo && $0.isChecked } == true }
        return folder.firstIndex(of: path).map { Array(folder[$0...]) } ?? [path]
    }

    /// The folder holding `path`, as a library path ("" at the top of the library).
    static func folder(of path: String) -> String {
        path.split(separator: "/").dropLast().joined(separator: "/")
    }

    /// The subscription day holding `path`, if it is one of the subscriptions' videos.
    static func subscriptionDay(of path: String, in snapshot: LibrarySnapshot) -> SubscriptionDay? {
        snapshot.subscriptions?.days.first { $0.paths.contains(path) }
    }

    /// Whether the card is a TV episode, for Go to Show and Mark All as Watched.
    func isEpisode(_ path: String, in snapshot: LibrarySnapshot?) -> Bool {
        snapshot?.file(at: path).map(ContinueList.isEpisode) ?? false
    }

    /// Mark as Watched: marked on every device, and off the Continue Watching row.
    func markWatched(_ card: ContinueCard) {
        PlayedMarks.shared.set(card.path, watched: true)
        remove(card)
    }

    /// Mark All as Watched: every episode of the card's show, and the show's cards off the row.
    func markShowWatched(_ card: ContinueCard, in snapshot: LibrarySnapshot?) {
        guard let snapshot else { return }
        let episodes = ContinueList.showEpisodes(of: card.path, in: snapshot)
        for path in episodes { PlayedMarks.shared.set(path, watched: true) }
        for other in cards(in: snapshot) where episodes.contains(other.path) { remove(other) }
        remove(card)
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
/// Line 056: Go to Show on the Mac — the Lyceum-relative folder to open in the Library, set by ContinueWatchingRow and
/// opened by the Mac's library view (FolderView's library, or HybridLibraryView on a Mac with no library folder of its own).
@MainActor
@Observable
final class ShowFolderRequest {
    static let shared = ShowFolderRequest()
    var folder: String?
}

struct ContinueWatchingRow: View {
    let snapshot: LibrarySnapshot?
    let play: (_ path: String, _ queue: [String]) -> Void
    /// Go to Show on iPhone, iPad and Apple TV: the library tab's pages (LibraryNavigation). Not passed on the Mac.
    #if !os(macOS)
    @Environment(LibraryNavigation.self) private var navigation: LibraryNavigation?
    #endif

    // REM  PICTURE TWICE AS BIG, TEXT AS IS — his ask 2026-12-12 on the living room Apple TV: "why is it blurry? and can the
    // REM  text stay as is but the image be 2x?" The cards are twice as wide (was 380 / 200); the font is unchanged.
    #if os(tvOS)
    private let width: CGFloat = 760, gap: CGFloat = 48
    #else
    private let width: CGFloat = 400, gap: CGFloat = 14
    #endif

    var body: some View {
        let cards = ContinueWatching.shared.cards(in: snapshot)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: gap) {
                ForEach(cards, id: \.path) { item in
                    let path = item.path
                    if let file = snapshot?.file(at: path) {
                        Button { play(path, ContinueWatching.shared.queue(for: path, in: snapshot)) } label: { card(file, item: item, at: PlayPositions.shared.place(path)?.seconds ?? 0) }
                            #if os(tvOS)
                            .buttonStyle(.card)
                            #else
                            .buttonStyle(.plain)
                            #endif
                            .accessibleContextMenu {
                                // Line 056: Go to Show, Mark as Watched, Mark All as Watched, then Remove from Continue Watching.
                                // Line 056e: his ask Dec 24: Go to {folder name} for any card in a folder, not only Go to Show on TV episodes.
                                let episode = ContinueWatching.shared.isEpisode(path, in: snapshot)
                                let folder = ContinueWatching.folder(of: path)
                                if !folder.isEmpty {
                                    Button { goToShow(folder) } label: { Label("Go to \(goToName(folder, path: path, episode: episode))", systemImage: episode ? "tv" : "folder") }
                                }
                                Button { ContinueWatching.shared.markWatched(item) } label: { Label("Mark as Watched", systemImage: "checkmark.circle") }
                                if episode {
                                    Button { ContinueWatching.shared.markShowWatched(item, in: snapshot) } label: { Label("Mark All as Watched", systemImage: "checkmark.circle.fill") }
                                }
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

    /// Line 056e: the name in "Go to {folder name}". The folder's own name, except for a TV episode in a season folder
    /// ("Star Blazers/Season 1"): then the series, by its Show tag or else the folder above the season, so it reads
    /// "Go to Star Blazers". The button still opens the folder holding the video.
    private func goToName(_ folder: String, path: String, episode: Bool) -> String {
        let name = (folder as NSString).lastPathComponent
        guard episode else { return name }
        if let show = snapshot?.file(at: path)?.info?.show?.trimmingCharacters(in: .whitespaces), !show.isEmpty { return show }
        let parent = ContinueWatching.folder(of: folder)
        if !parent.isEmpty, name.range(of: "^(season|series|staffel|s)\\s*\\d+", options: [.regularExpression, .caseInsensitive]) != nil {
            return (parent as NSString).lastPathComponent
        }
        return name
    }

    /// Opens the folder holding the card's video, its page in the library (line 056e: any folder, not only a show's).
    /// On iPhone, iPad and Apple TV each folder above it is opened too, so Back goes up one folder at a time.
    private func goToShow(_ folder: String) {
        #if os(macOS)
        ShowFolderRequest.shared.folder = folder
        #else
        navigation?.route = route(to: folder)
        #endif
    }

    #if !os(macOS)
    /// The folder's page, with each folder above it, so Back goes up one folder at a time as when browsing there.
    private func route(to folder: String) -> [LibraryRoute] {
        var parts: [String] = []
        return folder.split(separator: "/").map { part in
            parts.append(String(part))
            return LibraryRoute.folder(parts.joined(separator: "/"))
        }
    }
    #endif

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
// REM  056g — DECODED PICTURES KEPT. SharpPicture, SubscriptionCover and the small row icons decoded their JPEG / PNG
// REM  (UIImage(data:) / NSImage(data:)) on the main thread every time their body ran. The decoded picture is kept here,
// REM  keyed by the picture's bytes, so a redraw reuses it.
@MainActor
enum DecodedPictures {
    private final class Bytes: NSObject {
        let data: Data
        init(_ data: Data) { self.data = data }
        override var hash: Int { data.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Bytes)?.data == data }
    }
    private static let kept: NSCache<Bytes, AnyObject> = {
        let cache = NSCache<Bytes, AnyObject>()
        cache.countLimit = 400
        return cache
    }()

    static func image(_ data: Data) -> Image? {
        let key = Bytes(data)
        #if os(macOS)
        if let hit = kept.object(forKey: key) as? NSImage { return Image(nsImage: hit) }
        guard let image = NSImage(data: data) else { return nil }
        #else
        if let hit = kept.object(forKey: key) as? UIImage { return Image(uiImage: hit) }
        guard let image = UIImage(data: data) else { return nil }
        #endif
        kept.setObject(image, forKey: key)
        #if os(macOS)
        return Image(nsImage: image)
        #else
        return Image(uiImage: image)
        #endif
    }
}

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
        return DecodedPictures.image(data)
    }
}
