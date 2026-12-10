//
//  WatchMarks.swift
//  mediaworks
//
//  New, partway or watched — for everything in Subscriptions, the same on every device.
//
// REM  AMBER 2026-12-08 LINE 007, locked by him: "Unwatched marks like Podcasts and Mail. New items get a blue dot, and half-watched
// REM  ones show the time left. Standard badge counts show on each day folder, on the Subscriptions tab, and on the app icon.
// REM  Watching on any device clears the mark on all of your devices."
// REM  · iCLOUD: the same PlayPosition records as the stopping points, under a reserved name — no new CloudKit schema to deploy.
// REM  · THE NEWER CHANGE WINS, so Mark as Unwatched on one device is not undone by an older mark on another.
// REM  · THE COUNT is everything not watched to the end, as in Podcasts: new and partway together.
// REM  · NOTHING IS DELETED because of a mark (his 2026-12-07 "delete the videos manually after playing").
//

import SwiftUI
import Observation
import UserNotifications

enum WatchState: Equatable {
    case new
    /// Seconds left, when the length is known.
    case partway(left: Double?)
    case watched
}

/// Which library files were watched to the end. Lists and counts update the moment one changes.
@MainActor
@Observable
final class PlayedMarks {
    static let shared = PlayedMarks()

    struct Mark: Codable, Equatable { var watched: Bool; var when: Date }
    private static let key = "watchMarks", oldKey = "playedToEnd"
    private static let keep = 2000
    private var marks: [String: Mark]
    /// Goes up when a stopping point changes, so the time left is shown fresh.
    private var places = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let sends: Bool

    init(defaults: UserDefaults = .standard, sends: Bool = true) {
        self.defaults = defaults
        self.sends = sends
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([String: Mark].self, from: data) {
            marks = saved
        } else {
            // Builds before 324 kept only "played", on this device alone.
            marks = ((defaults.dictionary(forKey: Self.oldKey) as? [String: Date]) ?? [:]).mapValues { Mark(watched: true, when: $0) }
        }
    }

    func has(_ path: String) -> Bool { marks[path]?.watched == true }

    /// Played to the end. A file outside the library (a full path) is not marked.
    func add(_ path: String) { set(path, watched: true) }

    func set(_ path: String, watched: Bool, at when: Date = .now) {
        guard !path.hasPrefix("/") else { return }
        let mark = Mark(watched: watched, when: when)
        marks[path] = mark
        save()
        if sends { Task { await PositionCloud.store(Self.cloudKey(path), PlayPositions.Mark(seconds: watched ? 1 : 0, when: when)) } }
    }

    func placesChanged() { places += 1 }

    func state(_ path: String, length: Double?) -> WatchState {
        if has(path) { return .watched }
        _ = places
        let at = PlayPositions.shared.local(path)
        guard at > 0 else { return .new }
        return .partway(left: length.flatMap { $0 > at ? $0 - at : nil })
    }

    func unwatched(_ paths: [String]) -> Int { paths.count { !has($0) } }

    /// When each of these was marked watched — only the ones still marked watched (line 047, RemoveWatched.swift).
    func watchedTimes(_ paths: [String]) -> [String: Date] {
        var out: [String: Date] = [:]
        for path in paths { if let mark = marks[path], mark.watched { out[path] = mark.when } }
        return out
    }

    /// Another device's change, if it is newer. True when it changed something.
    @discardableResult
    func adopt(_ path: String, _ mark: Mark) -> Bool {
        guard mark.when > (marks[path]?.when ?? .distantPast) else { return false }
        marks[path] = mark
        return true
    }

    private func save() {
        if marks.count > Self.keep {
            marks = Dictionary(uniqueKeysWithValues: marks.sorted { $0.value.when > $1.value.when }.prefix(Self.keep).map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(marks) { defaults.set(data, forKey: Self.key) }
    }

    /// A "/" first and a NUL inside, so no library path can be it.
    private static func cloudKey(_ path: String) -> String { "/\u{0}watched\u{0}" + path }

    /// Brings these files' marks and stopping points up to date with iCloud, both ways.
    func sync(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        let found = await PositionCloud.fetchAll(paths + paths.map(Self.cloudKey))
        guard let found, !Task.isCancelled else { return }
        var changed = false
        for path in paths {
            if let place = found[path], PlayPositions.shared.adopt(path, place) { places += 1 }
            let cloud = found[Self.cloudKey(path)]
            if let cloud, adopt(path, Mark(watched: cloud.seconds > 0, when: cloud.when)) {
                changed = true
            } else if let mine = marks[path], mine.when.timeIntervalSince(cloud?.when ?? .distantPast) > 1 {
                // Changed here while iCloud could not be reached.
                await PositionCloud.store(Self.cloudKey(path), PlayPositions.Mark(seconds: mine.watched ? 1 : 0, when: mine.when))
            }
        }
        if changed { save() }
    }
}

/// "12 min left", "1 hr, 5 min left".
nonisolated func timeLeft(_ seconds: Double) -> String {
    Duration.seconds(max(60, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) + " left"
}

/// The mark beside a file in Subscriptions.
struct WatchMark: View {
    let state: WatchState

    var body: some View {
        switch state {
        case .new:
            Label { Text("New") } icon: { Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(.blue) }
                .foregroundStyle(.secondary)
        case .partway(let left):
            Label(left.map(timeLeft) ?? "Partway", systemImage: "circle.lefthalf.filled").foregroundStyle(.secondary)
        case .watched:
            Label("Watched", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        }
    }
}

/// How many in a day are not watched yet: a blue dot and the number, or nothing.
struct UnwatchedCount: View {
    let count: Int

    var body: some View {
        if count > 0 {
            HStack(spacing: 6) {
                Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(.blue)
                Text(count.formatted()).monospacedDigit().foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) unwatched")
        }
    }
}

// MARK: - The app icon

/// The number on the app icon. iPhone, iPad and Apple TV need a yes first; the Mac's Dock does not.
@MainActor
enum IconBadge {
    static func show(_ count: Int) {
        #if os(macOS)
        NSApp.dockTile.badgeLabel = count > 0 ? count.formatted() : nil
        #else
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
        #endif
    }

    #if !os(macOS)
    static let askedKey = "iconBadgeAsked"

    static var isOn: Bool? {
        get async {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            return settings.authorizationStatus == .notDetermined ? nil : settings.badgeSetting == .enabled
        }
    }

    /// Apple's question, the first time Subscriptions is opened with something in it. Asked once.
    static func askOnce() async {
        guard !UserDefaults.standard.bool(forKey: askedKey) else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: .badge)
    }
    #endif
}

/// On the app's tabs: keeps the marks in step with iCloud while the app is open, and the icon's number right.
struct WatchMarksKeeper: ViewModifier {
    let feed: SubscriptionFeed?
    @Environment(\.scenePhase) private var phase

    private var paths: [String] { feed?.allPaths ?? [] }

    func body(content: Content) -> some View {
        let paths = paths
        content
            .task(id: Moment(paths: paths, active: phase == .active)) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await PlayedMarks.shared.sync(paths)
                    await ContinueWatching.shared.sync()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .onChange(of: PlayedMarks.shared.unwatched(paths), initial: true) { _, count in IconBadge.show(count) }
    }

    private struct Moment: Equatable { var paths: [String]; var active: Bool }
}

#if !os(macOS)
/// Settings: whether the icon may show its number, and the way to change it.
// REM  HIS STANDING RULE (2026-11-06): every permission has an Access button in Settings — it asks if never answered, else opens
// REM  the app's page in the Settings app.
struct IconBadgeSection: View {
    @State private var isOn: Bool?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Section {
            Label {
                Text(isOn == true ? "App icon count is on" : "App icon count is off")
            } icon: {
                Image(systemName: isOn == true ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(isOn == true ? Color.green : Color.secondary)
            }
            Button("Access App Icon Count") {
                Task {
                    if await IconBadge.isOn == nil {
                        UserDefaults.standard.set(true, forKey: IconBadge.askedKey)
                        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: .badge)
                        isOn = await IconBadge.isOn
                        IconBadge.show(PlayedMarks.shared.unwatched(paths))
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        await UIApplication.shared.open(url)
                    }
                }
            }
            .accessibilityIdentifier("accessIconCount")
        } header: {
            Text("App Icon").font(.lyceumHeadline)
        } footer: {
            Text("The number on the icon is how many in Subscriptions you haven't watched. It updates while Mediaworks is open.").font(.lyceumBody)
        }
        .font(.lyceumBody)
        .task(id: phase) { isOn = await IconBadge.isOn }
    }

    private var paths: [String] { LibraryCache.load()?.subscriptions?.allPaths ?? [] }
}
#endif
