//
//  MoveToFolderSheet.swift
//  mediaworks
//
//  Move to Folder…: every folder in the library, to move one file into. One sheet for Mac, iPhone, iPad and Apple TV.
//
// REM  HIS ASK, 2026-10-27, for the Apple TV: long-press a file and "move to another folder". 2026-12-07 (Grok's 1559 note):
// REM  "the move to folder needs to be hard wired into media works" — so it is on every device now, and on each video in
// REM  Subscriptions: keeping one means moving it into a library folder.
// REM  Folders are indented by depth, in library order; the file's own folder is left out. The server holding the file does the
// REM  move (CacheRequest .moveItem) and never writes over a file. Nothing moves unless a folder is pressed here.
//

import SwiftUI

struct MoveToFolderSheet: View {
    /// The file, as a library path.
    let path: String
    let root: CachedFolder?
    /// Called with the chosen folder's library path.
    let move: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var taken: String?

    private var name: String { (path as NSString).lastPathComponent }

    nonisolated struct Choice: Identifiable, Equatable {
        var path: String
        var depth: Int
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
    }

    /// Every folder except the one the file is in.
    nonisolated static func choices(in root: CachedFolder?, for path: String) -> [Choice] {
        guard let root else { return [] }
        let here = (path as NSString).deletingLastPathComponent
        var out: [Choice] = []
        func walk(_ folder: CachedFolder, _ prefix: String, _ depth: Int) {
            for child in folder.folders {
                let p = prefix.isEmpty ? child.name : prefix + "/" + child.name
                if p != here { out.append(Choice(path: p, depth: depth)) }
                walk(child, p, depth + 1)
            }
        }
        walk(root, "", 0)
        return out
    }

    /// Whether the folder already has a file with this name — the server would refuse the move.
    nonisolated static func isTaken(_ name: String, in folder: String, of root: CachedFolder?) -> Bool {
        var here = root
        for part in folder.split(separator: "/").map(String.init) { here = here?.folders.first { $0.name == part } }
        return here?.files.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? false
    }

    var body: some View {
        let all = Self.choices(in: root, for: path)
        let shown = search.isEmpty ? all : all.filter { $0.path.localizedStandardContains(search) }
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { folder in
                        Button { choose(folder) } label: { row(folder) }
                            #if os(macOS)
                            .buttonStyle(.plain)
                            #endif
                    }
                    if shown.isEmpty { Text(all.isEmpty ? "There is no other folder." : "No folder matches.").foregroundStyle(.secondary) }
                } header: {
                    Text(name).font(.lyceumBody).textCase(nil)
                }
            }
            .font(.lyceumBody)
            .navigationTitle("Move to Folder")
            #if !os(tvOS)
            .searchable(text: $search, prompt: "Find a folder")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            #endif
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .alert("Already There", isPresented: Binding(get: { taken != nil }, set: { if !$0 { taken = nil } }), presenting: taken) { _ in
                Button("OK") { taken = nil }
            } message: { folder in
                Text("“\(folder)” already has a file named “\(name)”. Choose another folder.")
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }

    private func row(_ folder: Choice) -> some View {
        #if os(tvOS)
        let step: CGFloat = 40
        #else
        let step: CGFloat = 20
        #endif
        return VStack(alignment: .leading, spacing: 2) {
            Label(folder.name, systemImage: "folder")
            // A search result stands alone, so it says where it is.
            if !search.isEmpty, folder.depth > 0 {
                Text((folder.path as NSString).deletingLastPathComponent).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, search.isEmpty ? CGFloat(min(folder.depth, 5)) * step : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func choose(_ folder: Choice) {
        guard !Self.isTaken(name, in: folder.path, of: root) else { taken = folder.name; return }
        move(folder.path)
        dismiss()
    }
}
