//
//  SubscriptionsView.swift
//  mediaworks
//
//  Subscriptions on every screen: the days newest first, Play All, Move to Folder, Delete after playing, and Check for New Videos.
//
// REM  APPLE'S OWN PARTS ONLY (Grok's 1538 note, and his 2026-12-06 "dont do custom code is should comply with apples HIG"):
// REM  List, Label, ProgressView, and an alert with a destructive button.
// REM  DELETE ASKS FIRST. On iPhone, iPad and Apple TV, Instant Delete skips the question (his word 2026-12-07, InstantDelete.swift).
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

#if !os(macOS)
/// iPhone, iPad and Apple TV: the days, newest first.
struct SubscriptionsList: View {
    @Environment(MacLibrary.self) private var library

    var body: some View {
        List {
            if let feed = library.snapshot?.subscriptions {
                Section {
                    Button { library.send(CacheRequest(op: .refreshSubscriptions)) } label: {
                        Label("Check for New Videos", systemImage: "arrow.clockwise")
                    }
                    .disabled(feed.refreshing != nil || !feed.canRefresh)
                    .accessibilityIdentifier("refreshSubscriptions")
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
        .navigationTitle("Subscriptions")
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
    @State private var deleting: String?
    @State private var moving: MovingFile?
    @AppStorage(InstantDelete.key) private var instantDelete = false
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
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 14) {
                                FileLink(path: path, fallback: file, queue: paths, showsCheckbox: false, focus: $focused, onLeave: { land(after: path) }, watch: watchChoice(path))
                                #if os(tvOS)
                                moveButton(path).labelStyle(.iconOnly)
                                deleteButton(path).labelStyle(.iconOnly)
                                #endif
                            }
                            #if os(tvOS)
                            // REM  EACH BUTTON TAKES FOCUS BY ITSELF. With the list's own style the whole row is one button on Apple TV:
                            // REM  pressing right never reached Move to Folder or Delete (found in the simulator, 2026-12-07).
                            .buttonStyle(.bordered)
                            // Moving up or down lands on the video, never on the row's Delete.
                            .focusSection()
                            .defaultFocus($focused, path, priority: .userInitiated)
                            #endif
                            WatchMark(state: PlayedMarks.shared.state(path, length: file.info?.length))
                            #if os(iOS)
                            // Under the name, so a long title keeps the row's width on the smallest iPhone.
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 24) { moveButton(path); deleteButton(path) }
                                VStack(alignment: .leading, spacing: 4) { moveButton(path); deleteButton(path) }
                            }
                            .buttonStyle(.borderless)
                            #endif
                        }
                        #if os(iOS)
                        // As in Mail and Podcasts: swipe right for the mark.
                        .swipeActions(edge: .leading) {
                            let choice = watchChoice(path)
                            Button(choice.label, systemImage: PlayedMarks.shared.has(path) ? "circle.fill" : "checkmark.circle", action: choice.action).tint(.blue)
                        }
                        #endif
                    }
                }
            }
        }
        .font(.lyceumBody)
        .navigationTitle(SubscriptionDay(name: name, paths: []).shortTitle)
        .alert("Delete “\(deleting.map(title) ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { path in
            Button("Delete", role: .destructive) { trash(path) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your Mac moves the video to the library's Trash, where it stays 30 days.")
        }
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

    private func moveButton(_ path: String) -> some View {
        Button { moving = MovingFile(path: path) } label: { Label("Move to Folder", systemImage: "folder").frame(minHeight: 44) }
            .accessibilityHint("Keeps \(title(path)) in a folder you choose")
    }

    private func deleteButton(_ path: String) -> some View {
        Button(role: .destructive) { if instantDelete { trash(path) } else { deleting = path } } label: { Label("Delete", systemImage: "trash").frame(minHeight: 44) }
            #if os(iOS)
            .tint(.red)
            .foregroundStyle(.red)
            #endif
            .accessibilityHint("Moves \(title(path)) to the library's Trash\(instantDelete ? "" : ", after asking")")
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
    @State private var deleting: String?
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
                .contextMenu {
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
                            Text(title(path)).lineLimit(3)
                            Spacer()
                            WatchMark(state: PlayedMarks.shared.state(path, length: catalog.snapshot?.file(at: path)?.info?.length))
                            Button { play(path, in: day) } label: { Image(systemName: "play.fill") }
                                .accessibilityLabel("Play")
                                .lyceumHelp("Play — from this video to the end of the day's list")
                            Button { moving = MovingFile(path: path) } label: { Image(systemName: "folder") }
                                .accessibilityLabel("Move to Folder")
                                .lyceumHelp("Move to Folder — keep this video in a folder you choose")
                            Button(role: .destructive) { deleting = path } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete")
                                .lyceumHelp("Delete — move this video to the library's Trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .contextMenu(forSelectionType: String.self) { paths in
                        if let path = paths.first {
                            Button("Play") { play(path, in: day) }
                            let watched = PlayedMarks.shared.has(path)
                            Button(watched ? "Mark as New" : "Mark as Watched") { PlayedMarks.shared.set(path, watched: !watched) }
                            Button("Move to Folder…") { moving = MovingFile(path: path) }
                            Button("Delete…", role: .destructive) { deleting = path }
                        }
                    } primaryAction: { paths in play(paths.first, in: day) }
                    .onDeleteCommand { deleting = chosen }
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
        .alert("Delete “\(deleting.map(title) ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { path in
            Button("Delete", role: .destructive) { trash(path) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The video goes to the library's Trash, where it stays 30 days.")
        }
        .sheet(item: $moving) { file in
            MoveToFolderSheet(path: file.path, root: catalog.snapshot?.root) { move(file.path, to: $0) }
        }
        .alert("Subscriptions", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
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
