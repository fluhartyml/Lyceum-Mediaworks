// REM  Not on Apple TV (no web pages, Quick Look or file panes there) — the TV has its own screen (TVHome).
#if !os(tvOS)
//
//  ContentView.swift
//  mediaworks
//
//  Created by Michael Fluharty on 10/6/26.
//
//  Three views, switched at the top of the window and remembered: Library (browse your
//  collection by folder), Commander (two panes to organize), Theater (play). Until a
//  library is chosen, onboarding takes the whole window.
//

import SwiftUI
#if !os(tvOS)
import CoreSpotlight
#endif

struct ContentView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    #if !os(macOS)
    @State private var fromMac = MacLibrary()
    #endif
    #if os(iOS)
    @State private var showingAbout = false
    @State private var showingSettings = false
    // REM  WHERE MEDIAWORKS LOOKS — amber 004.1 (MyVideos.swift): Find Your Mac, or Only This iPhone/iPad. Asked once.
    @AppStorage(LibrarySource.key) private var sourceRaw = ""
    private var source: LibrarySource { LibrarySource(rawValue: sourceRaw) ?? .unasked }
    #endif
    #if os(macOS)
    // REM  SETUP IS OPTIONAL AND NEVER STALE — his TestFlight feedback on build 251, 2026-11-08: "this first se up process
    // REM  should NOT be manditory and you should be able to cancel out of any time" · "if it was force quit it should snart
    // REM  new or start where the user has to go into settings and manually set up". So the welcome screen shows at most
    // REM  once: decided at launch, and MachinesOnboardingView marks it seen the moment it appears. A force quit, Set Up
    // REM  Later or Continue all lead to the normal tabs; the machines are chosen in Settings → General from then on.
    @State private var setupOpen = !LibraryPartner.shared.machinesChosen
    /// Apple's record of the sidebar: the order he dragged, and what Settings → Modules turned off.
    @AppStorage(MacModules.key) private var customization: TabViewCustomization
    #endif

    #if os(macOS)
    /// A title picked in the Mac's search, waiting for the library to load (line 016).
    @State private var searchPick: String?

    private func openSearchPick() {
        guard let path = searchPick, LibraryCatalog.shared.snapshot?.file(at: path) != nil else { return }
        searchPick = nil
        library.nowPlaying = LyceumPlace.url(path)
        library.mode = .theater
    }

    /// Line 026: a title or playlist asked for through Siri or Shortcuts (SiriShortcuts.swift), once the library is here.
    /// The queue goes in before the file, so the Theater goes on through the playlist or folder.
    private func openSiriPick() {
        guard let pick = SiriPick.shared.request, let snapshot = LibraryCatalog.shared.snapshot, snapshot.file(at: pick.path) != nil else { return }
        SiriPick.shared.request = nil
        let queue = (pick.queue.isEmpty ? snapshot.siblings(of: pick.path) : pick.queue).filter { snapshot.file(at: $0)?.isChecked ?? true }
        library.theaterQueue = (queue.contains(pick.path) ? queue : [pick.path]).map { LyceumPlace.url($0) }
        library.nowPlaying = LyceumPlace.url(pick.path)
        library.mode = .theater
    }

    /// Line 015: the Continue Watching row above the Mac's library, when there is something in it.
    private func withContinueWatching(@ViewBuilder _ view: () -> some View) -> some View {
        let snapshot = LibraryCatalog.shared.snapshot
        return VStack(spacing: 0) {
            if !ContinueWatching.shared.paths(in: snapshot).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Continue Watching").font(.lyceumHeadline)
                    ContinueWatchingRow(snapshot: snapshot) { path, _ in
                        library.nowPlaying = LyceumPlace.url(path)
                        library.mode = .theater
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .clipped()
                Divider()
            }
            view()
        }
    }
    #endif

    var body: some View {
        Group {
            #if !os(macOS)
            // REM  ONLY THE MAC ASKS FOR THE LIBRARY FOLDER — his ruling, 2026-10-10 (FromYourMacView.swift).
            // REM  The Mac's cache once one has arrived (LibraryFromMac.swift); until then, where it comes from.
            #if os(iOS)
            if source == .unasked {
                LibrarySourceSetupView()
            } else if source.isDeviceOnly {
                OnThisDeviceView(library: fromMac)
            } else if fromMac.snapshot != nil {
                // REM  Library and Theater as two swipeable pages, and the full-screen player (PhonePlayer.swift, P01–P09).
                PhoneHome(library: fromMac)
            } else {
                FromYourMacView(checkNow: fromMac.checkNow)
            }
            #else
            if fromMac.snapshot != nil {
                #if os(iOS)
                // REM  Library and Theater as two swipeable pages, and the full-screen player (PhonePlayer.swift, P01–P09).
                PhoneHome(library: fromMac)
                #else
                MacLibraryView(library: fromMac)
                #endif
            } else {
                FromYourMacView(checkNow: fromMac.checkNow)
            }
            #endif
            #else
            if let root = library.root {
                modules { withContinueWatching { libraryView(root: root) } } commander: { CommanderView(root: root.url) }
            } else if library.needsWriteAccess {
                OnboardingView()
            } else if !LibraryPartner.shared.servers.isEmpty || !setupOpen {
                // REM  N20 — a Mac with no library folder of its own: the hybrid library from the servers.
                // REM  THE SAME THREE TABS ON EVERY MAC — his word, 2026-10-17: "it should also list the tabs library commander
                // REM  and theater. on all servers and clients". Commander starts in the Lyceum (LyceumPlace.swift).
                modules { withContinueWatching { HybridLibraryView() } } commander: { CommanderView(root: LyceumPlace.root) }
            } else {
                // REM  N20 — "the choose library folder to be choose media works machines". Shown whenever this Mac has no
                // REM  folder of its own AND no servers ticked — and only on the first launch (setupOpen, above).
                MachinesOnboardingView { setupOpen = false }
            }
            #endif
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            #if os(macOS)
            if library.root != nil { StatusBar() }
            #endif
        }
        #if os(macOS)
        // REM  BUFFERING + AUTOMATIC'S NOTICE for the panes' mini players (StartBuffer.swift); the Theater shows its own.
        .overlay { if library.mode != .theater { BufferingBadge() } }
        #endif
        #if os(macOS)
        // REM  THE MAC KEEPS THE CACHE CURRENT while a library is open — for the iPhone, iPad and Apple TV (LibraryCatalog.swift).
        // REM  Started here, but it RUNS IN THE BACKGROUND (LibraryCatalog.start): closing this window no longer stops serving.
        .task(id: library.root?.path) {
            guard let root = library.root?.url else { return }
            LibraryCatalog.shared.start(root, store: library) { library.report($0) }
            // REM  THE IMPORT DRIVE watches in the background too — it runs by itself once chosen (001c, I01).
            LibraryIntake.shared.start(store: library)
            // REM  CLONE & SYNC jobs with a schedule run by themselves (013, 001c).
            CloneSyncStore.shared.startSchedule(library: library)
        }
        // REM  REMOTE JOBS — listens if this Mac accepts jobs, and finishes any queue left from before a restart (N12).
        .task { JobWorker.shared.start() }
        // REM  IMPORTS THROUGH THE MASTER (ImportJobs.swift) — originals still waiting are offered again; the master's list resumes.
        .task { ImportOutbox.shared.resume(); if !ImportMaster.shared.open.isEmpty { ImportMaster.shared.start() } }
        // REM  A Mac with no library folder of its own still watches its drop folder — and sends to the master.
        .task { if library.root == nil { LibraryIntake.shared.start(store: library) } }
        // REM  SMART TVs (DLNA, 017/018) — serves if the user turned it on in Settings.
        .task { DLNAServer.shared.startIfOn() }
        // REM  TWO MACS, ONE LIBRARY (N16) — keeps the partner's half current if one is named.
        .task { if !LibraryPartner.shared.servers.isEmpty { LibraryPartner.shared.start() } }
        // REM  N20 — no library folder here: show (and, if ticked, serve) the servers' slices.
        .task(id: "\(library.root == nil)-\(LibraryPartner.shared.servers.isEmpty)") {
            if library.root == nil, !LibraryPartner.shared.servers.isEmpty {
                LibraryCatalog.shared.startWithoutLibrary(store: library) { library.report($0) }
            }
        }
        // REM  The Mac watches for an Apple TV running Lyceum, for Play on Apple TV and the remote window.
        .task { await TVRemote.shared.keepWatching() }
        // LINE 016 — the library in the Mac's search (LibrarySearch.swift). A pick plays in the Theater from where it was left.
        .task(id: LibraryCatalog.shared.snapshot?.made) {
            if let snapshot = LibraryCatalog.shared.snapshot, snapshot.root.fileCount > 0 { await LibrarySearch.shared.update(snapshot) }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { searchPick = LibrarySearch.path(from: $0); openSearchPick() }
        .onChange(of: LibraryCatalog.shared.snapshot?.made) { openSearchPick(); openSiriPick() }
        // Line 026: Siri and Shortcuts (SiriShortcuts.swift).
        .onChange(of: SiriPick.shared.request, initial: true) { openSiriPick() }
        .onChange(of: LibraryCatalog.shared.snapshot?.playlists?.keys.sorted()) { MediaworksShortcuts.libraryChanged() }
        // REM  E-012.1 (2): Apple Music starting stops the Theater's file (AppleMusic.swift).
        .task { AppleMusicPlayback.shared.stopOthers = { [library] in library.nowPlaying = nil } }
        #elseif os(iOS)
        // REM  ONLY THIS DEVICE NEVER LOOKS FOR A MAC (004.1): no search, so no Local Network pop-up — and none before the
        // REM  setup question is answered. Switching in Settings starts or stops the search at once (the task restarts).
        .task(id: sourceRaw) { if source == .mac { await fromMac.keepUpToDate() } }
        // LINE 016 — the library in the system's search (LibrarySearch.swift). A pick waits for PhoneHome, which has the player.
        .task(id: source == .mac ? fromMac.snapshot?.made : nil) {
            if source.isDeviceOnly { await LibrarySearch.shared.clear() }
            else if source == .mac, let snapshot = fromMac.snapshot { await LibrarySearch.shared.update(snapshot) }
        }
        .onContinueUserActivity(CSSearchableItemActionType) { fromMac.searchPick = LibrarySearch.path(from: $0) }
        // E-012.1: music over video reads its tags from this listing (MusicOverVideo.swift).
        .task { ScreensaverPairing.shared.library = fromMac }
        #else
        .task { await fromMac.keepUpToDate() }
        #endif
        // TMW.001 / TMW.005: this Mac, iPhone or iPad answers remotes like the Apple TV does (LocalRemote.swift).
        .task { LocalRemoteHost.shared.announce() }
        .modifier(LocalRemoteQuestion())
        .alert("Library", isPresented: Binding(get: { library.errorMessage != nil },
                                               set: { if !$0 { library.errorMessage = nil } })) {
            Button("OK") { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
        #if os(iOS)
        .sheet(isPresented: $showingAbout) { AboutView() }
        .sheet(isPresented: $showingSettings) {
            NavigationStack { SettingsView().navigationTitle("Settings") }
                .environment(library)
                .environment(fromMac)
        }
        #endif
    }

    #if os(macOS)
    /// The Mac's modules in Apple's own sidebar: drag one to move it; Settings → Modules turns one on or off.
    // REM  AMBER 2026-12-08 LINE 003, locked by him: "On the Mac, checkboxes in Settings and drag to reorder in the sidebar."
    // REM  This replaces the row of glyph buttons at the top of the window (2026-10-08): each module now shows its name.
    private func modules(@ViewBuilder library libraryPage: @escaping () -> some View,
                         @ViewBuilder commander: @escaping () -> some View) -> some View {
        @Bindable var library = library
        return TabView(selection: $library.mode) {
            ForEach(AppMode.allCases) { mode in
                Tab(mode.title, systemImage: mode.symbol, value: mode) {
                    switch mode {
                    case .library: libraryPage()
                    case .subscriptions: MacSubscriptionsView()
                    case .commander: NavigationStack { commander() }
                    case .theater: NavigationStack { TheaterView() }
                    case .status: NavigationStack { NetworkView(embedded: true) }
                    case .appleMusic: NavigationStack { AppleMusicView() }
                    }
                }
                .customizationID(mode.rawValue)
                .badge(mode == .subscriptions ? PlayedMarks.shared.unwatched(LibraryCatalog.shared.snapshot?.subscriptions?.allPaths ?? []) : 0)
            }
        }
        .modifier(WatchMarksKeeper(feed: LibraryCatalog.shared.snapshot?.subscriptions))
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($customization)
    }
    #endif

    private func libraryView(root: FolderNode) -> some View {
        @Bindable var library = library

        return NavigationSplitView {
            List(selection: $library.selection) {
                FolderTreeRow(node: root)
                    .id(library.treeVersion)
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 300)
            // Changes made on the server are not announced over a network share, so check
            // every 10 seconds and whenever the app comes back to the front.
            .task(id: root.path) {
                while !Task.isCancelled {
                    await library.refreshIfChanged()
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await library.refreshIfChanged() } }
            }
            // Line 056: Go to Show from a Continue Watching card opens the show's folder.
            .onChange(of: ShowFolderRequest.shared.folder) {
                guard let folder = ShowFolderRequest.shared.folder, let root = library.root?.url else { return }
                ShowFolderRequest.shared.folder = nil
                library.selection = FolderNode(url: root.appending(path: folder, directoryHint: .isDirectory))
            }
        } detail: {
            if let folder = library.selection {
                FolderView(folder: folder,
                           open: { url in library.selection = FolderNode(url: url) },
                           play: { url in
                               library.nowPlaying = url
                               library.mode = .theater
                           })
            } else {
                #if os(macOS)
                // REM  THE "WAITING FOR CALLER" PAGE — his idea, 2026-10-17: the network, where nothing is chosen yet.
                NetworkView(embedded: true, asClient: true)
                #else
                Text("Choose a folder in the sidebar")
                    .font(.lyceumBody)
                    .foregroundStyle(.secondary)
                #endif
            }
        }
    }
}

/// The bottom of the window: what the app is doing behind the scenes, one line at a time.
/// His ask, 2026-10-07. In Library view it also says when the share was last checked for
/// changes — the check only runs there, so the line is not shown where it would go stale.
private struct StatusBar: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if library.statusWorking {
                    ProgressView().controlSize(.small)
                }
                Text(library.statusTime, format: .dateTime.hour().minute().second())
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(library.status)
                    .lineLimit(2)
                    .lyceumHelp(library.status)
                Spacer(minLength: 20)
                if library.mode == .library, let checked = library.lastChecked {
                    Text("Checked for changes \(checked.formatted(.dateTime.hour().minute().second()))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .font(.lyceumBody)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }
}

/// One folder in the sidebar, with its open/closed state remembered across launches.
private struct FolderTreeRow: View {
    let node: FolderNode
    @Environment(LibraryStore.self) private var library

    var body: some View {
        if let children = node.children {
            DisclosureGroup(isExpanded: Binding(get: { library.isExpanded(node) },
                                                set: { library.setExpanded(node, $0) })) {
                ForEach(children) { FolderTreeRow(node: $0) }
            } label: {
                label
            }
        } else {
            label
        }
    }

    private var label: some View {
        Label(node.name, systemImage: "folder")
            .font(.lyceumBody)
            .tag(node)
    }
}

#Preview {
    ContentView()
        .environment(LibraryStore())
        .environment(MiniPlayer())
}
#endif
