//
//  PlayOn.swift
//  mediaworks
//
//  Play On: this device or an Apple TV — and the remote's Today and Screensaver sheets.
//
// REM  AMBER 2026-12-08 LINE 011 (TVRemote.swift). A standard menu with a checkmark on the current choice. Not AirPlay, so never its
// REM  symbol. One button named Screensaver instead of a "…" menu (his 2026-11-05). Trash asks first unless Instant Delete is on.
//

#if os(iOS) || os(macOS)
import SwiftUI

struct PlayOnMenu: View {
    let remote: TVRemote

    private var deviceSymbol: String {
        #if os(macOS)
        "macbook"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    /// The TVs found, and the one picked even while it is not answering.
    private var tvs: [RemoteTV] {
        guard let picked = remote.picked, !remote.tvs.contains(where: { $0.id == picked.id }) else { return remote.tvs }
        return remote.tvs + [picked]
    }

    var body: some View {
        Menu {
            Picker("Play On", selection: Binding(get: { remote.picked?.id }, set: { id in remote.pick(tvs.first { $0.id == id }) })) {
                Label(TVRemote.thisDevice, systemImage: deviceSymbol).tag(String?.none)
                ForEach(tvs) { Label($0.name, systemImage: "appletv").tag(String?.some($0.id)) }
            }
            .pickerStyle(.inline)
            if tvs.isEmpty { Text("To see an Apple TV here, open Mediaworks on it.") }
        } label: {
            Label(remote.target ?? TVRemote.thisDevice, systemImage: remote.target == nil ? deviceSymbol : "appletv")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityLabel("Play On")
        .accessibilityValue(remote.target ?? TVRemote.thisDevice)
        .accessibilityIdentifier("playOn")
    }
}

/// Why the remote has no buttons yet, or that the last TV was not there.
struct PlayOnNotice: View {
    let remote: TVRemote

    var body: some View {
        if let words { Text(words).multilineTextAlignment(.center).foregroundStyle(.secondary).accessibilityIdentifier("playOnNotice") }
    }

    private var words: String? {
        if let missing = remote.missing { return "\(missing) can't be reached, so playing is on \(TVRemote.thisDevice.lowercasedFirst)." }
        guard let target = remote.target else { return nil }
        guard let state = remote.state else { return "Connecting to \(target)…" }
        switch state.access {
        case .allowed: return nil
        case .asking: return "Answer the question on \(target) to let this device control it."
        case .refused: return "\(target) has not allowed this device. To ask again, pick it in Play On."
        case nil: return "Update Mediaworks on \(target) to control it from here."
        }
    }
}

private extension String {
    /// "This iPhone" in the middle of a sentence.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// The time, and what Listen Mode is showing: what the remote says besides the title.
struct RemoteStatusLines: View {
    let tv: RemoteState

    var body: some View {
        VStack(spacing: 6) {
            if tv.path != nil, let at = tv.elapsed, let length = tv.duration, length > 0 {
                Text("\(PlayPositions.clock(at))  ·  −\(PlayPositions.clock(length - at))").monospacedDigit()
                    .accessibilityLabel("\(PlayPositions.clock(at)) played, \(PlayPositions.clock(length - at)) left")
            }
            if tv.path != nil, tv.listening == true {
                Label(tv.visualizer.map { "Listen Mode · \($0)" } ?? "Listen Mode", systemImage: "headphones")
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// Today's subscriptions — or the newest day, when today has none yet. A pick plays on the TV from there on.
struct TodaySheet: View {
    let remote: TVRemote
    let snapshot: LibrarySnapshot?
    @AppStorage(SubscriptionOrder.key) private var newestFirst = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let feed = snapshot?.subscriptions
        let day = feed?.days.first
        let paths = day.flatMap { day in feed?.paths(day, newestFirst: newestFirst) } ?? []
        NavigationStack {
            List {
                if paths.isEmpty { Text("Nothing in Subscriptions yet.").foregroundStyle(.secondary) }
                ForEach(paths, id: \.self) { path in
                    Button { remote.playOnTV(path, queue: paths, shuffle: false); dismiss() } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(snapshot?.title(path) ?? path).foregroundStyle(Color.primary)
                                WatchMark(state: PlayedMarks.shared.state(path, length: snapshot?.file(at: path)?.info?.length))
                            }
                            Spacer()
                            if remote.state?.path == path { Image(systemName: "speaker.wave.2.fill").accessibilityLabel("Playing now") }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.lyceumBody)
            .navigationTitle(day.map { $0.date.map(Calendar.current.isDateInToday) == true ? "Today" : $0.shortTitle } ?? "Today")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
    }
}

/// What plays behind songs on the TV, and what to do with the screensaver showing now.
struct ScreensaverSheet: View {
    let remote: TVRemote
    let snapshot: LibrarySnapshot?
    let move: (_ path: String, _ folder: String) -> Void
    let trash: (_ path: String) -> Void
    #if os(macOS)
    // Instant Delete is the iPhone's, iPad's and Apple TV's switch. The Mac asks here; the file goes to the library's Trash.
    private let instantDelete = false
    #else
    @AppStorage(InstantDelete.key) private var instantDelete = false
    #endif
    @State private var moving: Item?
    @State private var deleting: String?
    @Environment(\.dismiss) private var dismiss

    private struct Item: Identifiable { let path: String; var id: String { path } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Behind songs", selection: Binding(get: { BehindSong(rawValue: remote.state?.behindSong ?? "") ?? .both },
                                                              set: { remote.act(.behindSong, value: $0.rawValue) })) {
                        ForEach(BehindSong.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("This changes the setting on \(remote.target ?? "the Apple TV"), starting with the next song.").font(.lyceumBody)
                }
                Section {
                    if let path = remote.state?.screensaver {
                        Text(snapshot?.title(path) ?? path)
                        Button { moving = Item(path: path) } label: { Label("Move to Folder", systemImage: "folder") }
                        Button(role: .destructive) { if instantDelete { remove(path) } else { deleting = path } } label: {
                            Label("Move to Trash", systemImage: "trash")
                        }
                    } else {
                        Text("No screensaver is showing.").foregroundStyle(.secondary)
                    }
                } header: { Text("Showing Now") }
            }
            .formStyle(.grouped)
            .font(.lyceumBody)
            .navigationTitle("Screensaver")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .alert("Move “\(deleting.map { snapshot?.title($0) ?? $0 } ?? "")” to the Trash?",
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { path in
            Button("Move to Trash", role: .destructive) { remove(path) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("It stays in the library's Trash for 30 days.") }
        .sheet(item: $moving) { item in
            MoveToFolderSheet(path: item.path, root: snapshot?.root) { folder in
                move(item.path, folder)
                remote.act(.nextScreensaver)
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 380)
        #endif
    }

    private func remove(_ path: String) {
        trash(path)
        remote.act(.nextScreensaver)
    }
}

extension LibrarySnapshot {
    func title(_ path: String) -> String { file(at: path)?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
}
#endif

#if os(tvOS)
import SwiftUI

/// The TV's question when a new device wants to control it. On the home screens and over the player; `active` picks the one in front.
struct RemoteQuestion: ViewModifier {
    let active: Bool
    @State private var access = RemoteAccess.shared

    func body(content: Content) -> some View {
        content.alert("Allow “\(access.asking?.name ?? "")” to control this Apple TV?",
                      isPresented: Binding(get: { active && access.asking != nil }, set: { _ in })) {
            Button("Allow") { access.answer(true) }
            Button("Don't Allow", role: .cancel) { access.answer(false) }
        } message: {
            Text("It can play, pause and change what's on in Mediaworks. You can remove it later in Settings.")
        }
    }
}

/// Settings on the TV: the devices allowed to control it.
struct RemoteDevicesSection: View {
    @State private var access = RemoteAccess.shared

    var body: some View {
        Section("Devices that can control this Apple TV") {
            if access.allowed.isEmpty { Text("None yet. Pick this Apple TV in Play On, on an iPhone, iPad or Mac.").foregroundStyle(.secondary) }
            ForEach(access.allowed.sorted { $0.value < $1.value }, id: \.key) { id, name in
                Button("Remove \(name)", role: .destructive) { access.remove(id) }
            }
        }
    }
}
#endif
