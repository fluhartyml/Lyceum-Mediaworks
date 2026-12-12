//
//  PodcastsView.swift
//  mediaworks
//
//  Subscriptions → Podcasts, the same on every device: the shows you follow, and finding one by name.
//
// REM  AMBER 2026-12-08 LINE 004 (Podcasts.swift). Apple's own parts only: List, TextField, Button. Each row's button is in plain
// REM  sight — no swipe or menu to know about.
//

import SwiftUI

struct PodcastsPage: View {
    let shows: [PodcastShow]
    let result: String?
    let add: (PodcastShow) -> Void
    let remove: (PodcastShow) -> Void

    @State private var words = ""
    @State private var found: [PodcastShow]?
    @State private var searching = false
    @State private var problem: String?
    @State private var search: Task<Void, Never>?

    var body: some View {
        List {
            Section {
                TextField("Show name", text: $words)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit(find)
                    .accessibilityIdentifier("podcastName")
                Button(action: find) { Label("Search", systemImage: "magnifyingglass") }
                    .disabled(words.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                    .accessibilityIdentifier("podcastSearch")
                if searching { ProgressView() }
                if let problem { Text(problem).foregroundStyle(.secondary) }
                if let found {
                    if found.isEmpty { Text("No podcasts found.").foregroundStyle(.secondary) }
                    ForEach(found) { show in
                        let added = shows.contains { $0.feed == show.feed }
                        row(show, added ? "Added" : "Add") { add(show) }.disabled(added)
                    }
                }
            } header: {
                Text("Find a Podcast")
            } footer: {
                Text("Adding a show downloads its newest episode, then each new one. Episodes go in the day they arrive.").font(.lyceumBody)
            }
            Section {
                if shows.isEmpty { Text("No podcasts yet.").foregroundStyle(.secondary) }
                ForEach(shows) { show in row(show, "Remove") { remove(show) } }
            } header: {
                Text("Your Podcasts")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let result { Text(result) }
                    if !shows.isEmpty { Text("Removing a show keeps the episodes you already have.") }
                }
                .font(.lyceumBody)
            }
        }
        .font(.lyceumBody)
        .navigationTitle("Podcasts")
        .onDisappear { search?.cancel() }
    }

    private func row(_ show: PodcastShow, _ action: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(show.title)
                if let author = show.author, author != show.title { Text(author).foregroundStyle(.secondary) }
            }
            Spacer()
            PodcastKindLabel(feed: show.feed)
            Button(action, action: run)
                .buttonStyle(.bordered)
                .fixedSize()
                .accessibilityLabel("\(action) \(show.title)")
                .accessibilityInputLabels([Text(action), Text("\(action) \(show.title)")])
        }
    }

    private func find() {
        let term = words.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return }
        search?.cancel()
        searching = true
        problem = nil
        search = Task {
            do {
                let shows = try await PodcastSearch.find(term)
                guard !Task.isCancelled else { return }
                found = shows
            } catch {
                guard !Task.isCancelled else { return }
                found = nil
                problem = "The search did not work: \(error.localizedDescription)"
            }
            searching = false
        }
    }
}

/// "Video" or "Audio" beside a show, read from its feed once and remembered while Mediaworks runs.
private struct PodcastKindLabel: View {
    let feed: URL
    @State private var isVideo: Bool?
    @MainActor private static var known: [URL: Bool] = [:]

    var body: some View {
        Group {
            if let isVideo {
                Label(isVideo ? "Video" : "Audio", systemImage: isVideo ? "film" : "waveform")
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .task(id: feed) {
            if let kept = Self.known[feed] { isVideo = kept; return }
            guard let found = await PodcastKind.isVideo(feed) else { return }
            Self.known[feed] = found
            isVideo = found
        }
    }
}

#if !os(macOS)
/// iPhone, iPad and Apple TV: the changes go to the Mac holding the subscriptions folder.
struct DevicePodcasts: View {
    @Environment(MacLibrary.self) private var library

    var body: some View {
        let feed = library.snapshot?.subscriptions
        PodcastsPage(shows: feed?.podcasts ?? [], result: feed?.podcastResult,
                     add: { send(.addPodcast, $0) }, remove: { send(.removePodcast, $0) })
    }

    private func send(_ op: CacheRequest.Op, _ show: PodcastShow) {
        library.send(CacheRequest(op: op, picture: try? JSONEncoder().encode(show)))
    }
}
#else
struct MacPodcasts: View {
    @State private var catalog = LibraryCatalog.shared
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let feed = catalog.snapshot?.subscriptions
        NavigationStack {
            PodcastsPage(shows: feed?.podcasts ?? [], result: feed?.podcastResult,
                         add: { change(.addPodcast, $0) }, remove: { change(.removePodcast, $0) })
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 520, idealHeight: 620)
        .alert("Podcasts", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func change(_ op: CacheRequest.Op, _ show: PodcastShow) {
        Task { problem = await catalog.changePodcast(op, show, device: nil) }
    }
}
#endif
