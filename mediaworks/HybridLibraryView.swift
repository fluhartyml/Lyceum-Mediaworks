// REM  Mac only.
#if os(macOS)
//
//  HybridLibraryView.swift
//  mediaworks
//
//  N20, step 4 — a Mac that is not a server (his words: "so macbook would not have server checked") has no library folder of
//  its own: its window shows the HYBRID library, read from the servers' slices — the iPad's way of browsing, on the Mac.
//  Folders and playlists down the side, files on the right. Play streams from the server that holds the file; Check, 👍 and
//  👎 go to that server, which is the only one that ever writes its files (N16).
//

import SwiftUI
import AVKit

private struct HybridFolder: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    let count: Int
    let children: [HybridFolder]?

    static func tree(_ folder: CachedFolder, _ prefix: String) -> [HybridFolder] {
        folder.folders.map { sub in
            let path = prefix.isEmpty ? sub.name : prefix + "/" + sub.name
            let kids = tree(sub, path)
            return HybridFolder(path: path, name: sub.name, count: sub.fileCount, children: kids.isEmpty ? nil : kids)
        }
    }
}

private enum Place: Hashable { case folder(String), playlist(String), recent }

private struct Row: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let file: CachedFile
    // The values each column sorts by — length as seconds, not as text.
    var checkOrder: Int { file.isChecked ? 0 : 1 }
    var name: String { file.info?.title ?? file.name }
    var artist: String { file.info?.artist ?? "" }
    var kind: String { file.info?.mediaKind ?? "" }
    var length: Double { file.info?.length ?? 0 }
    var server: String { file.host ?? Host.current().localizedName ?? "" }
}

struct HybridLibraryView: View {
    @State private var catalog = LibraryCatalog.shared
    @State private var partner = LibraryPartner.shared
    @State private var place: Place?
    @State private var selection = Set<String>()
    @Environment(LibraryStore.self) private var library
    @State private var problem: String?
    // REM  HIS WORD, 2026-10-13: "yes right click to rename on the mac" — the same rename the TV's Rename… row sends (PL2).
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deletingPlaylist: String?
    /// The files waiting for a name for their new watchlist (A-041).
    @State private var watchlistFor: Set<String>?
    /// The files waiting for a folder (line 032).
    @State private var moving: [String] = []
    // REM  HIS ASK, 2026-10-13: "can i right click a folder to either rename the folder or make a playlist from folder?" ·
    // REM  "yes build both include subfolders".
    @State private var renamingFolder: String?
    // REM  HIS ASK, 2026-10-13: "colums should be click the title and drag to rearange and colum width adjusts
    // REM  automatically upon double click" — the same as the Library view: dragged order remembered, edge double-click fits.
    @State private var columns = TableColumnCustomization<Row>()
    @AppStorage("hybridColumns") private var savedColumns = Data()
    // REM  HIS RULING, 2026-10-13: "plain click sorts up and down" — click a title for ▲, again for ▼. Remembered.
    @State private var sortOrder: [KeyPathComparator<Row>] = []
    @AppStorage("hybridSortKey") private var sortKey = ""
    @AppStorage("hybridSortAscending") private var sortAscending = true
    @Environment(\.openWindow) private var openWindow

    private var snapshot: LibrarySnapshot? { catalog.snapshot }

    /// The watchlists to add to — the plain "Watchlist" always offered first (A-041).
    private var watchlists: [String] {
        let names = (snapshot?.playlists?.keys.map { $0 } ?? []).filter(LibraryCache.isWatchlist).sorted(by: LibraryCache.playlistOrder)
        return names.contains(LibraryCache.watchlist) ? names : [LibraryCache.watchlist] + names
    }

    /// The Library table's right-click menu — also its accessibility actions (flat: no submenu).
    @ViewBuilder private func rowMenu(_ paths: Set<String>, flat: Bool = false) -> some View {
        Button("Play") { play(paths.first) }
        Divider()
        Button("Check") { send(.check, paths) }
        Button("Uncheck") { send(.uncheck, paths) }
        Button("👍 Thumbs Up") { send(.thumbsUp, paths) }
        Button("👎 Thumbs Down") { send(.thumbsDown, paths) }
        // REM  WATCHLISTS — amber A-041: put the selection on a watchlist; New Watchlist… names one.
        // REM  Flat for Accessibility (2026-12-09): an action can't open a submenu, so each list is its own action.
        if flat {
            ForEach(watchlists, id: \.self) { name in
                Button("Add to \(LibraryCache.watchlistTitle(name))") { send(.addToPlaylist, paths, playlist: name) }
            }
            Button("New Watchlist…") { newName = ""; watchlistFor = paths }
        } else {
            Menu("Add to Watchlist") {
                ForEach(watchlists, id: \.self) { name in
                    Button(LibraryCache.watchlistTitle(name)) { send(.addToPlaylist, paths, playlist: name) }
                }
                Divider()
                Button("New Watchlist…") { newName = ""; watchlistFor = paths }
            }
        }
        // REM  MOVE TO FOLDER — line 032, 2026-12-08: the Mac had it only in the Subscriptions window.
        Button("Move to Folder…") { moving = paths.sorted() }
        // REM  HIS ASK, 2026-10-13: "add remove from list on right click too". A Thumbs Up list takes the
        // REM  opposite of 👍 (unthumb); any other playlist loses just these files — the files themselves never move.
        if case .playlist(let name) = place {
            Divider()
            Button("Remove from “\(name)”") {
                LibraryCache.isThumbsUp(name) ? send(.unthumb, paths) : send(.removeFromPlaylist, paths, playlist: name)
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $place) {
                // REM  RECENTLY VIEWED — amber A-040: what this Mac stopped partway through, newest first.
                Label("Recently Viewed", systemImage: "clock.arrow.circlepath").tag(Place.recent)
                if let lists = snapshot?.playlists, !lists.isEmpty {
                    Section("Playlists") {
                        ForEach(lists.keys.sorted(by: LibraryCache.playlistOrder), id: \.self) { name in
                            Label("\(name)  (\(lists[name]?.count ?? 0))", systemImage: LibraryCache.isThumbsUp(name) ? "hand.thumbsup.fill" : LibraryCache.isWatchlist(name) ? "eye" : "music.note.list")
                                .tag(Place.playlist(name))
                                .accessibleContextMenu {
                                    Button("Rename…") { newName = name; renaming = name }
                                    Button("Delete Playlist…", role: .destructive) { deletingPlaylist = name }
                                }
                        }
                    }
                }
                Section("Lyceum") {
                    OutlineGroup(HybridFolder.tree(snapshot?.root ?? CachedFolder(name: ""), ""), children: \.children) { node in
                        Label("\(node.name)  (\(node.count))", systemImage: "folder").tag(Place.folder(node.path))
                            .accessibleContextMenu {
                                Button("Rename Folder…") { newName = node.name; renamingFolder = node.path }
                                Button("Make Playlist from Folder") { playlistFromFolder(node.path) }
                                // LINE 049 — the same item as the server's own Library (FolderShown.swift).
                                Toggle("Show on Other Devices", isOn: Binding(get: { LibraryCatalog.shared.isShownOnDevices(node.path) },
                                                                             set: { LibraryCatalog.shared.setShownOnDevices(node.path, $0) }))
                            }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 340)
        } detail: {
            VStack(spacing: 0) {
                if rows.isEmpty && place == nil {
                    // REM  THE "WAITING FOR CALLER" PAGE — his idea, 2026-10-17: the network, where nothing is chosen yet.
                    NetworkView(embedded: true, asClient: true)
                } else if rows.isEmpty {
                    ContentUnavailableView("Nothing here", systemImage: "rectangle.stack",
                                           description: Text("This folder or playlist has no media files."))
                } else {
                    Table(rows, selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) {
                        TableColumn("✓", value: \.checkOrder) { row in Text(cellText(row, "✓")) }.width(30).customizationID("check")
                        TableColumn("Name", value: \.name, comparator: .localizedStandard) { row in Text(cellText(row, "Name")) }.customizationID("name")
                        TableColumn("Artist", value: \.artist, comparator: .localizedStandard) { row in Text(cellText(row, "Artist")) }.customizationID("artist")
                        TableColumn("Media Kind", value: \.kind, comparator: .localizedStandard) { row in Text(cellText(row, "Media Kind")) }.customizationID("kind")
                        TableColumn("Length", value: \.length) { row in Text(cellText(row, "Length")) }.width(80).customizationID("length")
                        TableColumn("Server", value: \.server, comparator: .localizedStandard) { row in Text(cellText(row, "Server")) }.customizationID("server")
                    }
                    // REM  By title, not position — once he drags the columns around, a position names no column.
                    .background(ColumnFit(title: { fitWidth($0) }))
                    .onChange(of: columns) { if let data = try? JSONEncoder().encode(columns) { savedColumns = data } }
                    .onChange(of: sortOrder) { saveSort() }
                    .contextMenu(forSelectionType: String.self) { paths in
                        rowMenu(paths)
                    } primaryAction: { paths in play(paths.first) }
                    // REM  THE SAME MENU AS ACCESSIBILITY ACTIONS on the selected rows — his ask 2026-12-09 (AccessibleMenu.swift).
                    .accessibilityActions { rowMenu(selection, flat: true) }
                    Divider()
                    Text(roleLine).foregroundStyle(.secondary).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .toolbar {
                if snapshot?.subscriptions != nil {
                    Button { openWindow(id: "subscriptions") } label: { Label("Subscriptions", systemImage: "play.square.stack") }
                        .lyceumHelp("Subscriptions — the newest videos, day by day")
                }
                Button { openWindow(id: "remotejobs") } label: { Label("Remote Jobs", systemImage: "arrow.left.arrow.right") }
                Button { Task { await partner.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                SettingsLink { Label("Mediaworks Machines", systemImage: "gearshape") }
            }
        }
        .font(.lyceumBody)
        .onAppear {
            if let saved = try? JSONDecoder().decode(TableColumnCustomization<Row>.self, from: savedColumns) { columns = saved }
            restoreSort()
        }
        .sheet(isPresented: Binding(get: { !moving.isEmpty }, set: { if !$0 { moving = [] } })) {
            MoveToFolderSheet(paths: moving, root: snapshot?.root) { [moving] folder in
                selection = []
                Task { if let why = await LyceumPlace.moveFiles(moving, to: folder) { problem = "Not moved: \(why)." } }
            }
        }
        .alert("Rename Playlist", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let old = renaming { rename(old, to: newName) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("Delete “\(deletingPlaylist ?? "")”?", isPresented: Binding(get: { deletingPlaylist != nil }, set: { if !$0 { deletingPlaylist = nil } })) {
            Button("Delete", role: .destructive) { if let name = deletingPlaylist { deletePlaylist(name) }; deletingPlaylist = nil }
            Button("Cancel", role: .cancel) { deletingPlaylist = nil }
        } message: {
            Text("The playlist's file goes to the library's Trash. The media files in it are not touched.")
        }
        .alert("New Watchlist", isPresented: Binding(get: { watchlistFor != nil }, set: { if !$0 { watchlistFor = nil } })) {
            TextField("Name, like Weekend Movies", text: $newName)
            Button("Add") {
                if let paths = watchlistFor, LibraryCatalog.validName(LibraryCache.watchlistName(newName)) {
                    send(.addToPlaylist, paths, playlist: LibraryCache.watchlistName(newName))
                }
                watchlistFor = nil
            }
            Button("Cancel", role: .cancel) { watchlistFor = nil }
        }
        .alert("Rename Folder", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let path = renamingFolder { renameFolder(path, to: newName) }; renamingFolder = nil }
            Button("Cancel", role: .cancel) { renamingFolder = nil }
        }
        .alert("Library", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    /// Unsorted, a playlist keeps its own order and a folder its listing order.
    private var rows: [Row] {
        guard let snapshot, let place else { return [] }
        let list: [Row]
        switch place {
        case .folder(let path):
            guard let folder = DLNAContent.folder(snapshot.root, path) else { return [] }
            list = folder.files.filter { $0.kind != "other" }.map { Row(path: path + "/" + $0.name, file: $0) }
        case .playlist(let name):
            list = (snapshot.playlists?[name] ?? []).compactMap { p in snapshot.file(at: p).map { Row(path: p, file: $0) } }
        case .recent:
            // Newest first unless a column is clicked; each plays from its spot (the Theater's resume).
            list = PlayPositions.shared.recent().compactMap { item in snapshot.file(at: item.path).map { Row(path: item.path, file: $0) } }
        }
        return sortOrder.isEmpty ? list : list.sorted(using: sortOrder)
    }

    private static let sortKeys: [(String, PartialKeyPath<Row>)] = [
        ("check", \Row.checkOrder), ("name", \Row.name), ("artist", \Row.artist),
        ("kind", \Row.kind), ("length", \Row.length), ("server", \Row.server),
    ]

    private func saveSort() {
        guard let first = sortOrder.first else { sortKey = ""; return }
        sortKey = Self.sortKeys.first { $0.1 == first.keyPath }?.0 ?? ""
        sortAscending = first.order == .forward
    }

    private func restoreSort() {
        let order: SortOrder = sortAscending ? .forward : .reverse
        switch sortKey {
        case "check":  sortOrder = [KeyPathComparator(\Row.checkOrder, order: order)]
        case "name":   sortOrder = [KeyPathComparator(\Row.name, comparator: .localizedStandard, order: order)]
        case "artist": sortOrder = [KeyPathComparator(\Row.artist, comparator: .localizedStandard, order: order)]
        case "kind":   sortOrder = [KeyPathComparator(\Row.kind, comparator: .localizedStandard, order: order)]
        case "length": sortOrder = [KeyPathComparator(\Row.length, order: order)]
        case "server": sortOrder = [KeyPathComparator(\Row.server, comparator: .localizedStandard, order: order)]
        default:       sortOrder = []
        }
    }

    /// The words a column shows for a row — the cells and the double-click fit read the same text.
    private func cellText(_ row: Row, _ title: String) -> String {
        switch title {
        case "✓":          return row.file.isChecked ? "✓" : "—"
        case "Name":       return row.file.info?.title ?? row.file.name
        case "Artist":     return row.file.info?.artist ?? ""
        case "Media Kind": return row.file.info?.mediaKind ?? ""
        case "Length":     return row.file.info?.length.map { FolderView.lengthText($0) } ?? ""
        case "Server":     return row.file.host ?? Host.current().localizedName ?? ""
        default:           return ""
        }
    }

    /// The width that shows a column's longest entry (and its title) whole, at the app's 18 pt.
    private func fitWidth(_ title: String) -> CGFloat? {
        let font = PlatformFont.systemFont(ofSize: 18)
        func width(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
        return rows.reduce(width(title) + 24) { max($0, width(cellText($1, title)) + 16) }
    }

    // REM  WHAT THIS MAC IS, IN PLAIN WORDS — his catch, 2026-10-17: "not all macs will be servers. the screen says this
    // REM  mac is a server". Each server with ✓ when it answers.
    private var roleLine: String {
        let me = Host.current().localizedName ?? "This Mac"
        let role = partner.thisMacServes ? "\(me) is a server\(partner.isMasterHere ? " and the master" : "")" : "\(me) is a client"
        let list = partner.servers.sorted().map { name in
            (partner.snapshots[name] != nil ? "\(name) ✓" : "\(name) — \(partner.problems[name] ?? "asking…")")
                + (partner.decidedMaster == name ? " (master)" : "")
        }
        return list.isEmpty ? role + "." : role + " · " + list.joined(separator: " · ")
    }

    // REM  PLAY GOES TO THE THEATER TAB — the same as on a Mac with its own library (his "theater mode is theater mode",
    // REM  2026-10-17). The Theater streams it from the server holding it (LyceumPlace.swift).
    private func play(_ path: String?) {
        guard let path, snapshot?.file(at: path) != nil else { return }
        library.nowPlaying = LyceumPlace.url(path)
        library.mode = .theater
    }

    /// A playlist of the same name on several servers shows as one list, so every server that has it renames it.
    private func rename(_ old: String, to proposed: String) {
        let name = proposed.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != old else { return }
        guard snapshot?.playlists?[name] == nil else { problem = "There is already a playlist named “\(name)”."; return }
        let holders = partner.servers.filter { partner.snapshots[$0]?.playlists?[old] != nil }
        Task {
            for host in holders {
                var request = CacheRequest(op: .renamePlaylist, path: old, device: Host.current().localizedName ?? "Mac")
                request.newName = name
                if await partner.ask(request, to: host) == nil { problem = "\(host) did not respond — “\(old)” was not renamed there." }
            }
            if place == .playlist(old) { place = .playlist(name) }
            await partner.refresh()
        }
    }

    /// Every server holding the playlist deletes its part. None is asked unless all can read the request, so a playlist
    /// is never deleted on one mini and left on the other.
    private func deletePlaylist(_ name: String) {
        let holders = partner.servers.filter { partner.snapshots[$0]?.playlists?[name] != nil }
        let old = holders.filter { host in
            (partner.snapshots[host]?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) < LibraryCache.deletePlaylistBuild
        }
        guard old.isEmpty else {
            problem = old.joined(separator: " and ") + " is on a build older than \(LibraryCache.deletePlaylistBuild), which cannot delete a playlist yet. It arrives with the TestFlight update. Nothing was changed."
            return
        }
        Task {
            for host in holders {
                let request = CacheRequest(op: .deletePlaylist, path: name, device: Host.current().localizedName ?? "Mac")
                if await partner.ask(request, to: host) == nil { problem = "\(host) did not respond — “\(name)” was not deleted there." }
            }
            if place == .playlist(name) { place = nil }
            await partner.refresh()
        }
    }

    /// The servers holding a folder — or nil, with the reason shown, when one of them is too old to read the request.
    /// None is asked unless all can do it, so a folder is never renamed on one mini and left on the other.
    private func folderHolders(_ path: String) -> [String]? {
        let holders = partner.servers.filter { name in
            partner.snapshots[name].map { DLNAContent.folder($0.root, path) != nil } ?? false
        }
        let old = holders.filter { name in
            (partner.snapshots[name]?.serverBuild?.split(separator: " ").first.flatMap { Int($0) } ?? 0) < LibraryCache.folderRequestsBuild
        }
        guard old.isEmpty else {
            problem = old.joined(separator: " and ") + " is on a build older than \(LibraryCache.folderRequestsBuild), which cannot do this yet. It arrives with the TestFlight update. Nothing was changed."
            return nil
        }
        return holders
    }

    private func renameFolder(_ path: String, to proposed: String) {
        let name = proposed.trimmingCharacters(in: .whitespaces)
        let old = (path as NSString).lastPathComponent
        guard !name.isEmpty, name != old else { return }
        guard LibraryCatalog.validName(name) else { problem = "A folder name cannot contain “/” or “:”, or start with a period."; return }
        let parent = (path as NSString).deletingLastPathComponent
        let renamed = parent.isEmpty ? name : parent + "/" + name
        guard snapshot.flatMap({ DLNAContent.folder($0.root, renamed) }) == nil else { problem = "There is already a folder named “\(name)” there."; return }
        guard let holders = folderHolders(path) else { return }
        Task {
            for host in holders {
                var request = CacheRequest(op: .renameFolder, path: path, device: Host.current().localizedName ?? "Mac")
                request.newName = name
                if await partner.ask(request, to: host) == nil { problem = "\(host) did not respond — “\(old)” was not renamed there." }
            }
            await partner.refresh()
            if place == .folder(path) { place = .folder(renamed) }
        }
    }

    private func playlistFromFolder(_ path: String) {
        let name = (path as NSString).lastPathComponent
        guard let holders = folderHolders(path) else { return }
        Task {
            for host in holders {
                let request = CacheRequest(op: .playlistFromFolder, path: path, device: Host.current().localizedName ?? "Mac")
                if await partner.ask(request, to: host) == nil { problem = "\(host) did not respond — its files were not added to “\(name)”." }
            }
            await partner.refresh()
            place = .playlist(name)
        }
    }

    /// A change goes to the server that holds the file — it alone writes its files (N16).
    private func send(_ op: CacheRequest.Op, _ paths: Set<String>, playlist: String? = nil) {
        Task {
            for path in paths {
                guard let host = snapshot?.file(at: path)?.host else { continue }
                var request = CacheRequest(op: op, path: path, device: Host.current().localizedName ?? "Mac")
                request.playlist = playlist
                if await partner.ask(request, to: host) == nil { problem = "\(host) did not respond — “\((path as NSString).lastPathComponent)” was not changed." }
            }
            await partner.refresh()
        }
    }
}
#endif
