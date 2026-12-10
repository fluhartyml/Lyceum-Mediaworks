//
//  MoveToFolderSheet.swift
//  mediaworks
//
//  Move to Folder…: every folder in the library, to move a file (or, on the Mac, several) into. One sheet for Mac, iPhone, iPad and Apple TV.
//
// REM  HIS ASK, 2026-10-27, for the Apple TV: long-press a file and "move to another folder". 2026-12-07 (Grok's 1559 note):
// REM  "the move to folder needs to be hard wired into media works" — so it is on every device now, and on each video in
// REM  Subscriptions: keeping one means moving it into a library folder.
// REM  FOLDERS OPEN AND CLOSE — line 033, 2026-12-08. Every folder used to be in one long list, indented by depth. Mac, iPhone and
// REM  iPad: Apple's folder tree (OutlineGroup); the arrow opens a folder, its name picks it. tvOS has no such tree, so there one
// REM  folder opens at a time: a folder with folders in it opens, with "Move to" itself first; any other is picked at once.
// REM  ONE PRESS ON THE APPLE TV — his word 2026-12-09: "i think i had to select the destination twice once to find it and then
// REM  select it with a button press and then an execute with a button press again". Simple by default (his "simple by default"):
// REM  every folder in one list, indented under its parent, and one press moves it there. Settings → Advanced → Advanced Navigation
// REM  brings back the folders that open, now with the folder's own button to move it there and an Open › beside it.
// REM  A FOLDER MOVES TOO — his catch the same night: "you cant move a folder". A folder is never offered itself or a folder inside
// REM  it, and the Mac refuses one going inside itself anyway (LibraryCatalog.moveInLyceum).
// REM  A search still gives a plain list. The file's own folder can't be picked; it shows only when it holds other folders. The server holding the file does the
// REM  move (CacheRequest .moveItem) and never writes over a file. Nothing moves unless a folder is pressed here.
//

import SwiftUI

struct MoveToFolderSheet: View {
    /// The files, as library paths.
    let paths: [String]
    let root: CachedFolder?
    /// Called with the chosen folder's library path.
    let move: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var taken: Taken?
    #if os(tvOS)
    @AppStorage(AdvancedNavigation.key) private var advanced = false
    #endif

    private struct Taken { var name: String; var folder: String }

    init(paths: [String], root: CachedFolder?, move: @escaping (String) -> Void) {
        self.paths = paths
        self.root = root
        self.move = move
    }

    init(path: String, root: CachedFolder?, move: @escaping (String) -> Void) { self.init(paths: [path], root: root, move: move) }

    private var heading: String { paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count) files" }

    nonisolated struct Choice: Identifiable, Equatable {
        var path: String
        var depth: Int
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
    }

    nonisolated struct Branch: Identifiable, Hashable {
        var path: String
        /// False for the folder the files are already in.
        var canPick: Bool
        var children: [Branch]?
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
    }

    /// The same folders as `choices`, as a tree.
    nonisolated static func tree(in root: CachedFolder?, for paths: [String]) -> [Branch] {
        let pickable = Set(choices(in: root, for: paths).map(\.path))
        func branches(_ folder: CachedFolder, _ prefix: String) -> [Branch] {
            folder.folders.compactMap { child in
                let path = prefix.isEmpty ? child.name : prefix + "/" + child.name
                if paths.contains(path) { return nil }
                let inside = branches(child, path)
                guard pickable.contains(path) || !inside.isEmpty else { return nil }
                return Branch(path: path, canPick: pickable.contains(path), children: inside.isEmpty ? nil : inside)
            }
        }
        return root.map { branches($0, "") } ?? []
    }

    /// Every folder except the one the files are in. Files from several folders can go to any of them.
    nonisolated static func choices(in root: CachedFolder?, for paths: [String]) -> [Choice] {
        guard let root else { return [] }
        let homes = Set(paths.map { ($0 as NSString).deletingLastPathComponent })
        let here = homes.count == 1 ? homes.first : nil
        var out: [Choice] = []
        func walk(_ folder: CachedFolder, _ prefix: String, _ depth: Int) {
            for child in folder.folders {
                let p = prefix.isEmpty ? child.name : prefix + "/" + child.name
                // A folder being moved can't go into itself or anything inside it.
                if paths.contains(p) { continue }
                if p != here { out.append(Choice(path: p, depth: depth)) }
                walk(child, p, depth + 1)
            }
        }
        walk(root, "", 0)
        return out
    }

    /// Whether the folder already has a file or folder with this name — the server would refuse the move.
    nonisolated static func isTaken(_ name: String, in folder: String, of root: CachedFolder?) -> Bool {
        var here = root
        for part in folder.split(separator: "/").map(String.init) { here = here?.folders.first { $0.name == part } }
        let same: (String) -> Bool = { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
        return (here?.files.contains { same($0.name) } ?? false) || (here?.folders.contains { same($0.name) } ?? false)
    }

    var body: some View {
        let tree = Self.tree(in: root, for: paths)
        NavigationStack {
            List {
                TVListHeading(title: "Move to Folder")
                Section {
                    #if os(tvOS)
                    if advanced {
                        ForEach(tree) { row($0) }
                    } else {
                        ForEach(Self.choices(in: root, for: paths)) { flat($0) }
                    }
                    #else
                    if search.isEmpty {
                        OutlineGroup(tree, children: \.children) { row($0) }
                    } else {
                        let found = Self.choices(in: root, for: paths).filter { $0.path.localizedStandardContains(search) }
                        ForEach(found) { result($0) }
                        if found.isEmpty { Text("No folder matches.").foregroundStyle(.secondary) }
                    }
                    #endif
                    if tree.isEmpty { Text("There is no other folder.").foregroundStyle(.secondary) }
                } header: {
                    Text(heading).font(.lyceumBody).textCase(nil)
                }
            }
            #if os(tvOS)
            .navigationDestination(for: Branch.self) { folder in
                List {
                    TVListHeading(title: folder.name)
                    if folder.canPick {
                        Button { choose(folder.path) } label: { Label("Move to “\(folder.name)”", systemImage: "checkmark") }
                    }
                    ForEach(folder.children ?? []) { row($0) }
                }
                .font(.lyceumBody)
                .pageTitle(folder.name)
            }
            #endif
            .font(.lyceumBody)
            .pageTitle("Move to Folder")
            #if !os(tvOS)
            .searchable(text: $search, prompt: "Find a folder")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            #endif
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .alert("Already There", isPresented: Binding(get: { taken != nil }, set: { if !$0 { taken = nil } }), presenting: taken) { _ in
                Button("OK") { taken = nil }
            } message: { taken in
                Text("“\(taken.folder)” already has something named “\(taken.name)”. Choose another folder.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }

    @ViewBuilder
    private func row(_ folder: Branch) -> some View {
        #if os(tvOS)
        // Advanced Navigation: the name moves it there in one press; Open › goes inside. Each is its own button, so the remote
        // moves left and right between them (a row with the list's own style is one button on the TV).
        HStack(spacing: 30) {
            Button { choose(folder.path) } label: { Label(folder.name, systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading) }
                .disabled(!folder.canPick)
            if folder.children != nil {
                NavigationLink(value: folder) { Label("Open", systemImage: "chevron.right").labelStyle(.titleAndIcon) }
                    .accessibilityLabel("Open \(folder.name)")
            }
        }
        .buttonStyle(.bordered)
        .focusSection()
        #else
        Button { choose(folder.path) } label: {
            Label(folder.name, systemImage: "folder")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!folder.canPick)
        #endif
    }

    #if os(tvOS)
    /// Simple navigation: one press moves it there. Indented under the folder it is in.
    private func flat(_ folder: Choice) -> some View {
        Button { choose(folder.path) } label: {
            Label(folder.name, systemImage: "folder")
                .padding(.leading, CGFloat(folder.depth) * 50)
        }
        .accessibilityLabel(folder.depth > 0 ? "\(folder.name), in \((folder.path as NSString).deletingLastPathComponent)" : folder.name)
    }
    #endif

    #if !os(tvOS)
    /// A search result stands alone, so it says where it is.
    private func result(_ folder: Choice) -> some View {
        Button { choose(folder.path) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(folder.name, systemImage: "folder")
                if folder.depth > 0 { Text((folder.path as NSString).deletingLastPathComponent).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif

    private func choose(_ folder: String) {
        // A file already in the chosen folder stays there; it is not in its own way.
        let names = paths.filter { ($0 as NSString).deletingLastPathComponent != folder }.map { ($0 as NSString).lastPathComponent }
        if let name = names.first(where: { Self.isTaken($0, in: folder, of: root) }) { taken = Taken(name: name, folder: (folder as NSString).lastPathComponent); return }
        move(folder)
        dismiss()
    }
}
