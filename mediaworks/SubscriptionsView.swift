//
//  SubscriptionsView.swift
//  mediaworks
//
//  Subscriptions on every screen: the days newest first, Play All, Move to Folder, Delete after playing, and Check for New Videos.
//
// REM  APPLE'S OWN PARTS ONLY (Grok's 1538 note, and his 2026-12-06 "dont do custom code is should comply with apples HIG"):
// REM  List, Label, ProgressView, and an alert with a destructive button.
// REM  DELETE DOES NOT ASK AGAIN — his word 2026-12-09: choosing Delete is the answer; the video waits 30 days in the library's Trash.
//

import SwiftUI

/// What Check for New Videos is doing, in words — the same on every screen.
private struct RefreshStatus: View {
    let feed: SubscriptionFeed

    var body: some View {
        if let since = feed.refreshing {
            HStack(spacing: 12) {
                ProgressView()
                Text("Checking for new videos since \(since.formatted(date: .omitted, time: .shortened))")
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        } else if let problem = feed.problem {
            Text(problem).foregroundStyle(.secondary)
        } else if !feed.canRefresh {
            Text("Checking is off: the subscriptions folder has no .refresh-requests folder.").foregroundStyle(.secondary)
        } else {
            if let result = feed.result { Text(result).foregroundStyle(.secondary).accessibilityIdentifier("checkResult") }
            if let podcasts = feed.podcastResult { Text(podcasts).foregroundStyle(.secondary) }
        }
    }
}

/// The order a day shows and plays in, on this device. Kept across launches.
// REM  LINE 006, 2026-12-08: a standard sort menu with two choices, starting on his "oldest first newest last".
enum SubscriptionOrder { static let key = "subscriptionsNewestFirst" }

private struct DaySortPicker: View {
    @AppStorage(SubscriptionOrder.key) private var newestFirst = false

    var body: some View {
        #if os(tvOS)
        // On the Apple TV a menu picker shows only the choice; this one says what it is too.
        Menu {
            choices.pickerStyle(.inline)
        } label: {
            Label("Sort: \(newestFirst ? "Newest First" : "Oldest First")", systemImage: "arrow.up.arrow.down")
        }
        .accessibilityIdentifier("daySort")
        #else
        choices.pickerStyle(.menu).accessibilityIdentifier("daySort")
        #endif
    }

    private var choices: some View {
        Picker(selection: $newestFirst) {
            Text("Oldest First").tag(false)
            Text("Newest First").tag(true)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }
}

/// The video whose Move to Folder sheet is open.
private struct MovingFile: Identifiable {
    let path: String
    var id: String { path }
}

// REM  BIG POSTERS IN SUBSCRIPTIONS — his asks 2026-12-12: "can you display album art for each video? … especially the
// REM  subscriptions tab on my screen, its very dull", then "i am kind of wanting the video posters to be large almost hero
// REM  like" and "yes do it" to: the first video of the day fills the top as a hero with its title and Play over it, the
// REM  rest are big 16:9 cards below — as Apple's TV app does.
// REM  The picture is the one built into the file (yt-dlp puts the creator's thumbnail there; an MKV's is read by
// REM  MKVPicture.swift). The cache's 96 px icon shows at once; the full-size picture then comes from the Mac holding the
// REM  file (/art/), because the icon stretched to a hero is a blur (his "the album art is fuzzy", 2026-10-27).

/// Full-size subscription pictures already fetched, so scrolling back never asks the Mac twice.
// Also used by Continue Watching (ContinueWatching.swift).
@MainActor
enum SubscriptionArt {
    private static var kept: [String: Data] = [:]
    private static var missing: Set<String> = []

    static func load(_ path: String) async -> Data? {
        if let data = kept[path] { return data }
        if missing.contains(path) { return nil }
        let data = await fetch(path)
        if let data { kept[path] = data } else { missing.insert(path) }
        if kept.count > 200 { kept.removeAll() }
        return data
    }

    private static func fetch(_ path: String) async -> Data? {
        #if os(macOS)
        // This Mac's own library: read the file. Another Mac's: ask it for /art/, as the iPhone does.
        guard let host = LyceumPlace.holder(of: path) else {
            guard let url = LibraryCatalog.shared.libraryRoot?.appending(path: path) else { return nil }
            return await LibraryCatalog.artworkOrFrame(of: url)
        }
        guard let media = await LibraryPartner.shared.mediaURL(path, on: host),
              let url = URL(string: media.absoluteString.replacingOccurrences(of: "/media/", with: "/art/")) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, NSImage(data: data) != nil else { return nil }
        return data
        #else
        return await MacLibrary.artwork(path)
        #endif
    }
}

/// A video's picture, filling whatever frame it is given (16:9 by default). No picture: a film symbol.
// REM  Decorative for VoiceOver — the title beside or over it already names the video.
struct SubscriptionCover: View {
    let path: String
    let icon: Data?
    @State private var full: Data?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let image {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: path) { full = await SubscriptionArt.load(path) }
    }

    private var image: Image? {
        guard let data = full ?? icon else { return nil }
        return DecodedPictures.image(data)
    }
}

/// The hero: the day's first video, its picture wide across the top with the title and Play over it.
private struct SubscriptionHero<Actions: View>: View {
    let path: String
    let icon: Data?
    let title: String
    let detail: String?
    let play: () -> Void
    @ViewBuilder let actions: () -> Actions

    #if os(tvOS)
    private let maxWidth: CGFloat = 1200
    #else
    private let maxWidth: CGFloat = 900
    #endif

    var body: some View {
        SubscriptionCover(path: path, icon: icon)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.lyceumHeadline).lineLimit(3)
                    if let detail { Text(detail).font(.lyceumBody).lineLimit(1) }
                    HStack(spacing: 12) {
                        Button(action: play) { Label("Play", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("heroPlay")
                        actions()
                    }
                }
                .foregroundStyle(.white)
                .padding(20)
                .padding(.top, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
                // REM  Contrast for the white text over any picture (his rule: Claude's text pops). YouTube thumbnails carry
                // REM  their own big lettering, so the band goes nearly solid under the title (seen on 375, 2026-12-12).
                .background(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.8), location: 0.35),
                                                   .init(color: .black.opacity(0.9), location: 1)],
                                           startPoint: .top, endPoint: .bottom))
            }
            .clipShape(.rect(cornerRadius: 14))
            .frame(maxWidth: maxWidth)
    }
}

#if !os(macOS)
/// iPhone, iPad and Apple TV: the days, newest first.
struct SubscriptionsList: View {
    @Environment(MacLibrary.self) private var library

    private func checkButton(_ feed: SubscriptionFeed) -> some View {
        Button("Check for New Videos", systemImage: "arrow.clockwise") { library.send(CacheRequest(op: .refreshSubscriptions)) }
            .disabled(feed.refreshing != nil || !feed.canRefresh)
            .accessibilityIdentifier("refreshSubscriptions")
    }

    var body: some View {
        List {
            if let feed = library.snapshot?.subscriptions {
                Section {
                    #if os(tvOS)
                    checkButton(feed)          // 030: the first row here, where the remote reaches it; in the top bar on iPhone and iPad
                    #endif
                    RefreshStatus(feed: feed)
                    if let podcasts = feed.podcasts {
                        NavigationLink { DevicePodcasts().tvFooter() } label: {
                            HStack {
                                Label("Podcasts", systemImage: "antenna.radiowaves.left.and.right")
                                Spacer()
                                Text("\(podcasts.count)").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityIdentifier("podcasts")
                    }
                }
                Section {
                    if feed.days.isEmpty { Text("No videos yet. New ones show here by day.").foregroundStyle(.secondary) }
                    ForEach(feed.days) { day in
                        NavigationLink {
                            SubscriptionDayList(name: day.name).tvFooter()
                        } label: {
                            TextSizeRow {
                                Label(day.title, systemImage: "calendar")
                                Spacer(minLength: 0)
                                UnwatchedCount(count: PlayedMarks.shared.unwatched(day.paths))
                            }
                        }
                    }
                }
            } else {
                Text("Subscriptions is not available from your Mac right now.").foregroundStyle(.secondary)
            }
        }
        .font(.lyceumBody)
        .pageTitle("Channels")
        #if os(iOS)
        .toolbar {
            if let feed = library.snapshot?.subscriptions { ToolbarItem(placement: .topBarTrailing) { checkButton(feed) } }
        }
        #endif
        .task(id: library.snapshot?.subscriptions?.days.isEmpty == false) {
            if library.snapshot?.subscriptions?.days.isEmpty == false { await IconBadge.askOnce() }
        }
        // While a refresh runs, the Mac is asked every 10 seconds instead of every minute.
        .task(id: library.snapshot?.subscriptions?.refreshing != nil) {
            while !Task.isCancelled, library.snapshot?.subscriptions?.refreshing != nil {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { library.checkNow() }
            }
        }
    }
}

/// One day's videos: play them straight through, delete the ones you are done with.
// REM  056g — as in the folder list: the focus lives outside the list, so Up / Down no longer redraws every poster.
private struct SubscriptionDayList: View {
    let name: String
    @FocusState private var focused: String?

    var body: some View {
        let rows = SubscriptionDayRows(name: name, focused: $focused)
        #if os(tvOS)
        rows.equatable()
        #else
        rows
        #endif
    }
}

private struct SubscriptionDayRows: View, Equatable {
    let name: String
    @Environment(MacLibrary.self) private var library
    @State private var moving: MovingFile?
    // REM  KEEP YOUR PLACE AFTER A DELETE — his catch, 2026-10-28, as in the folder list.
    var focused: FocusState<String?>.Binding

    nonisolated static func == (a: Self, b: Self) -> Bool { a.name == b.name }
    @State private var landing: String?

    private var day: SubscriptionDay? { library.snapshot?.subscriptions?.days.first { $0.name == name } }
    #if os(tvOS)
    private static let heroWidth: CGFloat = 1200
    private static let cardWidth: CGFloat = 640
    #else
    private static let heroWidth: CGFloat = 900
    private static let cardWidth: CGFloat = 560
    #endif
    @AppStorage(SubscriptionOrder.key) private var newestFirst = false
    private var paths: [String] {
        guard let day, let feed = library.snapshot?.subscriptions else { return [] }
        return feed.paths(day, newestFirst: newestFirst)
    }

    private func title(_ path: String) -> String {
        library.snapshot?.file(at: path)?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    var body: some View {
        List {
            TVListHeading(title: SubscriptionDay(name: name, paths: []).shortTitle)
            if paths.isEmpty {
                Text("No videos left from this day.").foregroundStyle(.secondary)
            } else {
                Section {
                    PlayAllButtons(paths: paths)
                    if day?.date != nil { DaySortPicker() }
                    let left = PlayedMarks.shared.unwatched(paths)
                    Button { for path in paths { PlayedMarks.shared.set(path, watched: left > 0) } } label: {
                        Label(left > 0 ? "Mark All as Watched" : "Mark All as New", systemImage: left > 0 ? "checkmark.circle" : "circle.fill")
                    }
                    .accessibilityIdentifier("markAll")
                }
            }
            Section {
                ForEach(paths, id: \.self) { path in
                    if let file = library.snapshot?.file(at: path) {
                        // REM  028 and 029, decided by his line 013 ("apple Human Interface Guidelines superceed me"): a row is just the video.
                        // REM  Move to Folder and Delete are swipe actions and press-and-hold choices on iPhone and iPad, as in Mail, and
                        // REM  press-and-hold choices on the Apple TV. They were two buttons on every row.
                        // REM  BIG POSTERS (his 2026-12-12): the picture above each row, the first one hero-wide. The row under it stays
                        // REM  the same FileLink, so playing, swipes, press-and-hold and Apple TV focus are unchanged.
                        VStack(alignment: .leading, spacing: 10) {
                        SubscriptionCover(path: path, icon: file.info?.thumbnail)
                            .clipShape(.rect(cornerRadius: path == paths.first ? 14 : 10))
                            .frame(maxWidth: path == paths.first ? Self.heroWidth : Self.cardWidth, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            #if os(tvOS)
                            FileLink(path: path, fallback: file, queue: paths, showsCheckbox: false, focus: focused, onLeave: { land(after: path) }, watch: watchChoice(path), showsPreview: false)
                                // REM  EACH BUTTON TAKES FOCUS BY ITSELF. With the list's own style the whole row is one button on Apple TV:
                                // REM  pressing left never reached the checkbox's side of the row (found in the simulator, 2026-12-07).
                                .buttonStyle(.bordered)
                                // Moving up or down lands on the video.
                                .focusSection()
                                .defaultFocus(focused, path, priority: .userInitiated)
                            #else
                            // REM  Amber 05.012 (c) (LOCKED, Michael Dec 13): the New dot sits beside the title, as Apple's Podcasts marks a new episode.
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if case .new = PlayedMarks.shared.state(path, length: file.info?.length) {
                                    Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(.blue).accessibilityLabel("New")
                                }
                                FileLink(path: path, fallback: file, queue: paths, showsCheckbox: false, focus: focused, onLeave: { land(after: path) }, watch: watchChoice(path), delete: { trash(path) }, showsPreview: false)
                            }
                            #endif
                            #if os(tvOS)
                            WatchMark(state: PlayedMarks.shared.state(path, length: file.info?.length))
                            #else
                            if case .new = PlayedMarks.shared.state(path, length: file.info?.length) {} else {
                                WatchMark(state: PlayedMarks.shared.state(path, length: file.info?.length))
                            }
                            #endif
                        }
                        }
                        #if os(iOS)
                        // As in Mail and Podcasts: swipe right for the mark.
                        .swipeActions(edge: .leading) {
                            let choice = watchChoice(path)
                            Button(choice.label, systemImage: PlayedMarks.shared.has(path) ? "circle.fill" : "checkmark.circle", action: choice.action).tint(.blue)
                        }
                        // Swipe left for these two. A full swipe does nothing by itself.
                        // REM  Delete is red but has no destructive role: with the role, the list takes the row away at once, before the Mac has it.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash") { trash(path) }.tint(.red)
                            Button("Move to Folder", systemImage: "folder") { moving = MovingFile(path: path) }.tint(.indigo)
                        }
                        #endif
                    }
                }
            }
        }
        .font(.lyceumBody)
        .pageTitle(SubscriptionDay(name: name, paths: []).shortTitle)
        .onChange(of: paths) {
            if let landing { focused.wrappedValue = landing; self.landing = nil }
        }
        .sheet(item: $moving) { file in
            MoveToFolderSheet(path: file.path, root: library.snapshot?.root) { folder in
                land(after: file.path)
                library.send(CacheRequest(op: .moveItem, path: file.path, newName: folder))
            }
        }
    }

    /// The row to land on once this one is gone: the next, or the one before it.
    private func land(after path: String) {
        guard let i = paths.firstIndex(of: path) else { return }
        landing = i + 1 < paths.count ? paths[i + 1] : (i > 0 ? paths[i - 1] : nil)
    }

    private func watchChoice(_ path: String) -> (label: String, action: () -> Void) {
        let watched = PlayedMarks.shared.has(path)
        return (watched ? "Mark as New" : "Mark as Watched", { PlayedMarks.shared.set(path, watched: !watched) })
    }

    private func trash(_ path: String) {
        land(after: path)
        library.send(CacheRequest(op: .trash, path: path))
    }

}
#endif

#if os(macOS)
/// Window → Subscriptions, on a server or a client Mac: days on the left, that day's videos on the right.
struct MacSubscriptionsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.openWindow) private var openWindow
    @State private var catalog = LibraryCatalog.shared
    @State private var selected: String?
    @State private var chosen: String?
    @State private var moving: MovingFile?
    @State private var asking = false
    @State private var showingPodcasts = false
    @State private var problem: String?

    private var feed: SubscriptionFeed? { catalog.snapshot?.subscriptions }
    @AppStorage(SubscriptionOrder.key) private var newestFirst = false
    /// The chosen day, already in the order the sort menu asks for.
    private var day: SubscriptionDay? {
        guard let feed, var day = feed.days.first(where: { $0.name == selected }) else { return nil }
        day.paths = feed.paths(day, newestFirst: newestFirst)
        return day
    }

    private func title(_ path: String) -> String {
        catalog.snapshot?.file(at: path)?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    var body: some View {
        // REM  NO NESTED SPLIT VIEW — the empty strip he saw on 375 (2026-12-12, "yes fix the empty strip"). Inside the main
        // REM  window's sidebar, a NavigationSplitView counted that sidebar's width twice, so the videos started 320 points too
        // REM  far right. The days and the videos now sit side by side, with the same list and the same width.
        HStack(spacing: 0) {
            List(feed?.days ?? [], selection: $selected) { day in
                HStack {
                    Label(day.title, systemImage: "calendar")
                    Spacer()
                    UnwatchedCount(count: PlayedMarks.shared.unwatched(day.paths))
                }
                .tag(day.name)
                .accessibleContextMenu {
                    Button("Mark All as Watched") { for path in day.paths { PlayedMarks.shared.set(path, watched: true) } }
                    Button("Mark All as New") { for path in day.paths { PlayedMarks.shared.set(path, watched: false) } }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 320)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if let feed { RefreshStatus(feed: feed) }
                if let day {
                    HStack(spacing: 12) {
                        Text(day.title).font(.lyceumHeadline)
                        Spacer()
                        if day.date != nil {
                            DaySortPicker().fixedSize().lyceumHelp("Sort — the order this day shows and plays in, by when each was published")
                        }
                        Button { play(day.paths.first, in: day) } label: { Label("Play All", systemImage: "play.fill") }
                            .lyceumHelp("Play All — this day's videos in order, in the Theater")
                        Button { if let first = day.paths.first { TVRemote.shared.playOnTV(first, queue: day.paths) } } label: {
                            Label("Play on Apple TV", systemImage: "appletv")
                        }
                        .disabled(!TVRemote.shared.isAllowed)
                        .lyceumHelp(TVRemote.shared.offReason ?? "Play on Apple TV — this day's videos in order")
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if let first = day.paths.first {
                                SubscriptionHero(path: first, icon: catalog.snapshot?.file(at: first)?.info?.thumbnail,
                                                 title: title(first), detail: detail(first), play: { play(first, in: day) }) {
                                    cardButtons(first)
                                        .buttonStyle(.bordered)
                                }
                                .frame(maxWidth: .infinity)
                                .contextMenu { videoMenu(first, in: day) }
                                // REM  THE SAME MENU AS ACCESSIBILITY ACTIONS — his ask 2026-12-09 (AccessibleMenu.swift).
                                .accessibilityActions { videoMenu(first, in: day) }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 20, alignment: .top)],
                                      alignment: .leading, spacing: 24) {
                                ForEach(day.paths.dropFirst(), id: \.self) { path in
                                    VStack(alignment: .leading, spacing: 8) {
                                        Button { play(path, in: day) } label: {
                                            SubscriptionCover(path: path, icon: catalog.snapshot?.file(at: path)?.info?.thumbnail)
                                                .clipShape(.rect(cornerRadius: 10))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Play \(title(path))")
                                        .lyceumHelp("Play — from this video to the end of the day's list")
                                        Text(title(path)).lineLimit(3)
                                        HStack(spacing: 12) {
                                            WatchMark(state: PlayedMarks.shared.state(path, length: catalog.snapshot?.file(at: path)?.info?.length))
                                            Spacer()
                                            cardButtons(path)
                                                .buttonStyle(.borderless)
                                        }
                                    }
                                    .contextMenu { videoMenu(path, in: day) }
                                    .accessibilityActions { videoMenu(path, in: day) }
                                }
                            }
                        }
                        .padding(.bottom, 16)
                    }
                } else if feed == nil {
                    ContentUnavailableView("No Subscriptions Folder", systemImage: "play.square.stack",
                                           description: Text("On the Mac that holds your library, choose it in Settings → General → Subscriptions.").font(.lyceumBody))
                } else {
                    ContentUnavailableView(feed?.days.isEmpty == true ? "No Videos Yet" : "Choose a Day", systemImage: "calendar")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: $showingPodcasts) { MacPodcasts() }
        .toolbar {
            Button { showingPodcasts = true } label: { Label("Podcasts", systemImage: "antenna.radiowaves.left.and.right") }
                .disabled(feed?.podcasts == nil)
                .lyceumHelp("Podcasts — find, add and remove shows")
            Button { refresh() } label: { Label("Check for New Videos", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(asking || feed?.refreshing != nil || feed?.canRefresh != true)
                .lyceumHelp("Check for New Videos — ask for new subscription videos now (⌘R)")
        }
        .font(.lyceumBody)
        .frame(minWidth: 820, minHeight: 500)
        .onAppear { if selected == nil { selected = feed?.days.first?.name } }
        .sheet(item: $moving) { file in
            MoveToFolderSheet(path: file.path, root: catalog.snapshot?.root) { move(file.path, to: $0) }
        }
        .alert("Subscriptions", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    /// Play, Move to Folder and Delete for one video — on its card, and on the hero beside Play.
    @ViewBuilder private func cardButtons(_ path: String) -> some View {
        Button { moving = MovingFile(path: path) } label: { Image(systemName: "folder") }
            .accessibilityLabel("Move to Folder")
            .lyceumHelp("Move to Folder — keep this video in a folder you choose")
        Button(role: .destructive) { trash(path) } label: { Image(systemName: "trash") }
            .accessibilityLabel("Delete")
            .lyceumHelp("Delete — move this video to the library's Trash")
    }

    /// The hero's second line: the channel (the part of the file name before " - ") and the length.
    private func detail(_ path: String) -> String? {
        let file = catalog.snapshot?.file(at: path)
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let channel = file?.info?.artist ?? name.components(separatedBy: " - ").first.flatMap { $0 == name ? nil : $0 }
        let length = file?.info?.length.map { Duration.seconds($0).formatted(.time(pattern: $0 >= 3600 ? .hourMinuteSecond : .minuteSecond)) }
        return [channel, length].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    /// The right-click menu for one video of a day — also its accessibility actions.
    @ViewBuilder private func videoMenu(_ path: String?, in day: SubscriptionDay) -> some View {
        if let path {
            Button("Play") { play(path, in: day) }
            let watched = PlayedMarks.shared.has(path)
            Button(watched ? "Mark as New" : "Mark as Watched") { PlayedMarks.shared.set(path, watched: !watched) }
            Button("Move to Folder…") { moving = MovingFile(path: path) }
            // REM  No question after it — his word 2026-12-09, one ask not two. The video waits 30 days in the library's Trash.
            Button("Delete", role: .destructive) { trash(path) }
        }
    }

    private func play(_ path: String?, in day: SubscriptionDay) {
        guard let path else { return }
        library.theaterQueue = day.paths.map { LyceumPlace.url($0) }
        library.nowPlaying = LyceumPlace.url(path)
        library.mode = .theater
        // REM  The Theater is in the main window. One already open comes forward; opening a second would play the video twice.
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized) }) {
            main.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }

    private func refresh() {
        asking = true
        Task {
            problem = await catalog.refreshSubscriptions(device: nil)
            asking = false
        }
    }

    private func move(_ path: String, to folder: String) {
        let name = title(path)
        Task {
            if let p = await LyceumPlace.move([path], to: folder) { problem = "“\(name)” was not moved: \(p)." }
            else if catalog.snapshot?.file(at: path) != nil {
                problem = "“\(name)” is still in its old folder. The server could not move it."
            }
        }
    }

    /// Always the library's Trash, whatever "Delete instantly" says.
    private func trash(_ path: String) {
        let name = title(path)
        Task {
            if let p = await LyceumPlace.trash([path]) { problem = "“\(name)” was not deleted: \(p)." }
            else if catalog.snapshot?.subscriptions?.days.contains(where: { $0.paths.contains(path) }) == true {
                problem = "“\(name)” is still in the library. The server could not move it to the Trash."
            }
        }
    }
}
#endif
