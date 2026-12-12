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

/// A video's cover picture beside its title: the picture built into the file (yt-dlp puts the creator's thumbnail there).
// REM  His ask 2026-12-12 10:1x: "can you display album art for each video? … especially the subscriptions tab on my
// REM  screen, its very dull". The picture comes from the cache every device already has (CachedInfo.thumbnail), so it
// REM  shows on a client Mac, iPhone, iPad and Apple TV with no extra trip to the server. No picture: a film symbol.
// REM  Decorative for VoiceOver — the title beside it already names the video.
private struct SubscriptionCover: View {
    let data: Data?

    #if os(tvOS)
    private let width: CGFloat = 192
    #else
    private let width: CGFloat = 96
    #endif

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(.quaternary)
            .overlay {
                if let image {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "film").font(.system(size: width * 0.25)).foregroundStyle(.secondary)
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(.rect(cornerRadius: 6))
            .accessibilityHidden(true)
    }

    private var image: Image? {
        guard let data else { return nil }
        #if os(macOS)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return UIImage(data: data).map { Image(uiImage: $0) }
        #endif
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
        .pageTitle("Subscriptions")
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
private struct SubscriptionDayList: View {
    let name: String
    @Environment(MacLibrary.self) private var library
    @State private var moving: MovingFile?
    // REM  KEEP YOUR PLACE AFTER A DELETE — his catch, 2026-10-28, as in the folder list.
    @FocusState private var focused: String?
    @State private var landing: String?

    private var day: SubscriptionDay? { library.snapshot?.subscriptions?.days.first { $0.name == name } }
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
                        HStack(spacing: 12) {
                        SubscriptionCover(data: file.info?.thumbnail)
                        VStack(alignment: .leading, spacing: 4) {
                            #if os(tvOS)
                            FileLink(path: path, fallback: file, queue: paths, showsCheckbox: false, focus: $focused, onLeave: { land(after: path) }, watch: watchChoice(path))
                                // REM  EACH BUTTON TAKES FOCUS BY ITSELF. With the list's own style the whole row is one button on Apple TV:
                                // REM  pressing left never reached the checkbox's side of the row (found in the simulator, 2026-12-07).
                                .buttonStyle(.bordered)
                                // Moving up or down lands on the video.
                                .focusSection()
                                .defaultFocus($focused, path, priority: .userInitiated)
                            #else
                            FileLink(path: path, fallback: file, queue: paths, showsCheckbox: false, focus: $focused, onLeave: { land(after: path) }, watch: watchChoice(path), delete: { trash(path) })
                            #endif
                            WatchMark(state: PlayedMarks.shared.state(path, length: file.info?.length))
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
            if let landing { focused = landing; self.landing = nil }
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
        NavigationSplitView {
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
            .navigationSplitViewColumnWidth(min: 320, ideal: 360)
        } detail: {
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
                    List(day.paths, id: \.self, selection: $chosen) { path in
                        HStack(spacing: 12) {
                            SubscriptionCover(data: catalog.snapshot?.file(at: path)?.info?.thumbnail)
                            Text(title(path)).lineLimit(3)
                            Spacer()
                            WatchMark(state: PlayedMarks.shared.state(path, length: catalog.snapshot?.file(at: path)?.info?.length))
                            Button { play(path, in: day) } label: { Image(systemName: "play.fill") }
                                .accessibilityLabel("Play")
                                .lyceumHelp("Play — from this video to the end of the day's list")
                            Button { moving = MovingFile(path: path) } label: { Image(systemName: "folder") }
                                .accessibilityLabel("Move to Folder")
                                .lyceumHelp("Move to Folder — keep this video in a folder you choose")
                            Button(role: .destructive) { trash(path) } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete")
                                .lyceumHelp("Delete — move this video to the library's Trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .contextMenu(forSelectionType: String.self) { paths in
                        videoMenu(paths.first, in: day)
                    } primaryAction: { paths in play(paths.first, in: day) }
                    // REM  THE SAME MENU AS ACCESSIBILITY ACTIONS on the selected rows — his ask 2026-12-09 (AccessibleMenu.swift).
                    .accessibilityActions { videoMenu(chosen, in: day) }
                    .onDeleteCommand { if let chosen { trash(chosen) } }
                } else if feed == nil {
                    ContentUnavailableView("No Subscriptions Folder", systemImage: "play.square.stack",
                                           description: Text("On the Mac that holds your library, choose it in Settings → General → Subscriptions.").font(.lyceumBody))
                } else {
                    ContentUnavailableView(feed?.days.isEmpty == true ? "No Videos Yet" : "Choose a Day", systemImage: "calendar")
                }
            }
            .padding(16)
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
