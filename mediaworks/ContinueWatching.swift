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

nonisolated enum ContinueList {
    static let keep = 100

    static func merged(_ a: [String: ContinueEntry], _ b: [String: ContinueEntry]) -> [String: ContinueEntry] {
        let all = a.merging(b) { x, y in
            ContinueEntry(opened: max(x.opened, y.opened), removed: [x.removed, y.removed].compactMap { $0 }.max())
        }
        guard all.count > keep else { return all }
        return Dictionary(uniqueKeysWithValues: all.sorted { ($0.value.opened, $0.key) > ($1.value.opened, $1.key) }.prefix(keep).map { ($0.key, $0.value) })
    }

    /// The videos to show, the one stopped last first.
    static func paths(_ list: [String: ContinueEntry], in snapshot: LibrarySnapshot, place: (String) -> PlayPositions.Mark?) -> [String] {
        list.compactMap { path, entry -> (String, Date)? in
            guard entry.isListed, let mark = place(path), mark.seconds > 0,
                  let file = snapshot.file(at: path), file.isVideo, file.isChecked else { return nil }
            return (path, mark.when)
        }
        .sorted { ($0.1, $0.0) > ($1.1, $1.0) }
        .map(\.0)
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
        return ContinueList.paths(list, in: snapshot) { PlayPositions.shared.place($0) }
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
        let paths = ContinueWatching.shared.paths(in: snapshot)
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: gap) {
                ForEach(paths, id: \.self) { path in
                    if let file = snapshot?.file(at: path) {
                        Button { play(path, paths) } label: { card(file, path: path, at: PlayPositions.shared.place(path)?.seconds ?? 0) }
                            #if os(tvOS)
                            .buttonStyle(.card)
                            #else
                            .buttonStyle(.plain)
                            #endif
                            .accessibleContextMenu {
                                Button { ContinueWatching.shared.remove(path) } label: { Label("Remove from Continue Watching", systemImage: "minus.circle") }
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

    private func card(_ file: CachedFile, path: String, at seconds: Double) -> some View {
        let length = file.info?.length ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            Color.secondary.opacity(0.15)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { SharpPicture(path: path, icon: file.info?.thumbnail) }
                .clipShape(.rect(cornerRadius: 10))
            if length > seconds { ProgressView(value: seconds, total: length).accessibilityHidden(true) }
            Text(file.info?.title ?? (file.name as NSString).deletingPathExtension).lineLimit(2).multilineTextAlignment(.leading)
            Text(length > seconds ? timeLeft(length - seconds) : "Stopped at \(PlayPositions.clock(seconds))").foregroundStyle(.secondary).lineLimit(1)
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
