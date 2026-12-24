//
//  PlayPositions.swift
//  mediaworks
//
//  Where every file was left, on every device — a file picks up where it stopped, whichever screen played it last.
//
// REM  HIS ASK, 2026-10-19: "make it remember position for every file on all devices" — after "can it remember play
// REM  position like itunes does?" iTunes keeps its bookmark in its own library database, not in the file's tags, so there
// REM  is nothing in a file to read; Mediaworks keeps its own. Before this the Mac's Theater kept ONE position (the last
// REM  file) and nothing else resumed.
// REM  · THE NAME of a mark is the file's path inside the library — the same on the Mac, iPhone, iPad and TV. A file outside
// REM    the library (a Commander pane on some other drive) is kept by its full path, on that Mac only.
// REM  · EACH DEVICE keeps its own marks, so it works with no network. iCloud keeps one small record per file in the private
// REM    database, in encrypted fields like the library copy (LibraryCloud.swift). The newer of the two wins.
// REM  · BARELY STARTED or NEARLY FINISHED = from the top next time — and that is saved too, so an older half-way mark on
// REM    another device does not win.
// REM  · A file moved or renamed by Mediaworks keeps its place (LibraryCatalog.filesMoved).

import Foundation
import SwiftUI
import AVFoundation
import CloudKit
import CryptoKit

@MainActor
final class PlayPositions {
    static let shared = PlayPositions()

    /// Told the library path of a file played to the end — the Mac's catalog or the device's library takes it out of
    /// every watchlist (amber A-041).
    var onFinished: ((String) -> Void)?

    nonisolated struct Mark: Codable, Sendable, Equatable {
        var seconds: Double
        var when: Date
    }

    /// Fewer seconds in than `lead`, or closer to the end than `tail`, and a file starts from the top next time.
    static let lead: Double = 5, tail: Double = 10
    /// Marks kept on a device, newest first — Apple TV keeps settings small.
    private static let keep = 2000
    /// While a file plays, iCloud hears at most this often; pause, stop or a change of file tells it at once.
    private static let cloudEvery: TimeInterval = 30
    /// This device's copy is written at most this often while playing.
    private static let saveEvery: TimeInterval = 5
    private static let defaultsKey = "playPositions"

    private var marks: [String: Mark]
    private var sent: [String: Date] = [:]
    private var savedAt = Date.distantPast

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Mark].self, from: data) {
            marks = saved
        } else {
            marks = [:]
        }
    }

    /// Kept only on this Mac — a full path, not a place in the library.
    private static func isSynced(_ key: String) -> Bool { !key.hasPrefix("/") }

    /// This device's mark for `key`, in seconds — no waiting on iCloud.
    func local(_ key: String) -> Double { marks[key]?.seconds ?? 0 }
    func place(_ key: String) -> Mark? { marks[key] }

    /// Takes in iCloud's newer stopping points for these files, and another device's reset. True when one changed.
    func sync(_ keys: [String]) async -> Bool {
        guard !keys.isEmpty, let found = await PositionCloud.fetchAll(keys + [Self.cloudResetKey]) else { return false }
        let before = keys.map { marks[$0] }
        adopt(cloudReset: found[Self.cloudResetKey])
        for key in keys { if let mark = found[key] { _ = adopt(key, mark) } }
        return before != keys.map { marks[$0] }
    }

    // REM  RECENTLY VIEWED — amber A-040, "a 'Recently viewed' row that resumes where you stopped" (FilmNoir, IMG_0798); the
    // REM  sheet's standing word 2026-11-06, "the rest are yes … please use it as a roadmap to code". Built 2026-11-09.
    // REM  The files this device stopped partway through, newest first — library files only (a mark at 0 = finished or
    // REM  barely started, so it is left out). Each opens at its spot through the same resume as always.
    /// Library files stopped partway on this device, newest first.
    // REM  EVERY FILE TOUCHED — his word 2026-11-09 ~15:0x on the TV: "it shouldnt matter if played skipped or stopped, it
    // REM  should show here if a media file is 'touched'". Each file a player loads is noted (touch) with the time; Recently
    // REM  Viewed lists every touched library file, newest first. Stopped partway → its spot (seconds > 0, resumes there);
    // REM  played through or skipped → seconds 0 ("Played", starts at the top). Newest 200 kept on this device.
    private static let touchedKey = "recentlyTouched"
    private static var touched: [String: Date] {
        (UserDefaults.standard.dictionary(forKey: touchedKey) as? [String: Date]) ?? [:]
    }

    // REM  CLEAR MEANS ALL — his catch 2026-11-09: "i clicked once and it partially cleared so i had to click clear again".
    // REM  The list shows the newest few and Clear hid only those, so older ones moved up. Now it hides every one.
    /// Clear Recently Viewed: every title this device has touched or stopped, not just the ones on screen.
    func clearRecent() {
        hideFromRecent(Array(Set(Self.touched.keys).union(marks.keys.filter { Self.isSynced($0) })))
    }

    /// A player loaded this file — it belongs on Recently Viewed whatever happens next.
    func touch(_ key: String) {
        guard Self.isSynced(key) else { return }
        var all = Self.touched
        all[key] = .now
        if all.count > 200 { for old in all.sorted(by: { $0.value < $1.value }).prefix(all.count - 200) { all[old.key] = nil } }
        UserDefaults.standard.set(all, forKey: Self.touchedKey)
        ContinueWatching.shared.opened(key)
    }

    func recent(limit: Int = 200) -> [(path: String, seconds: Double, when: Date)] {
        let hidden = Self.hiddenFromRecent
        // REM  ONLY WHAT THIS DEVICE PLAYED. Every stopping point used to be added too, which let in screensavers from behind songs and,
        // REM  once the points synced (lines 007 and 015), videos from other devices. Fixed 2026-12-08.
        var latest: [String: Date] = Self.touched
        for (key, when) in latest { if let mark = marks[key], mark.seconds > 0 { latest[key] = max(when, mark.when) } }
        return latest.filter { key, when in hidden[key].map { when > $0 } ?? true }
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { ($0.key, marks[$0.key]?.seconds ?? 0, $0.value) }
    }

    // REM  REMOVE / CLEAR RECENTLY VIEWED — his yes 2026-11-09 ~14:5x ("yes build both"). Taking a title off the list keeps
    // REM  the file AND its saved spot; it is only hidden from Recently Viewed until it is played again (a newer mark).
    private static let hiddenKey = "recentlyViewedHidden"
    private static var hiddenFromRecent: [String: Date] {
        (UserDefaults.standard.dictionary(forKey: hiddenKey) as? [String: Date]) ?? [:]
    }

    /// Off Recently Viewed on this device; back the next time it's played.
    func hideFromRecent(_ keys: [String]) {
        var hidden = Self.hiddenFromRecent
        for key in keys { hidden[key] = .now }
        UserDefaults.standard.set(hidden, forKey: Self.hiddenKey)
    }

    /// "12:34" or "1:02:03".
    static func clock(_ seconds: Double) -> String {
        let t = max(0, Int(seconds))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    // REM  RESET PLAYBACK POSITIONS — his "yes build the reset playback positions", 2026-11-16 ~17:0x, after asking "can the
    // REM  media works settings have a reset video playback position?". One button in Settings on every client (Mac, iPhone,
    // REM  iPad, TV — all clients are equal). It clears this device's marks and leaves ONE dated "reset" note in iCloud
    // REM  (the same PlayPosition record type, a reserved name — no new CloudKit schema to deploy). Every device then treats
    // REM  any mark older than that date as gone: its own copy on the next play, and iCloud's old records, which stay but
    // REM  are never believed again. A file played after the reset keeps its new spot as usual.
    // REM  Recently Viewed keeps its list (it has its own Clear); the files themselves are never touched.
    private static let resetKey = "playPositionsResetAt"
    /// The reserved iCloud name for the reset note — a "/" first and a NUL inside, so no library path can be it.
    private static let cloudResetKey = "/\u{0}playPositionsReset"
    private var resetAt: Date { (UserDefaults.standard.object(forKey: Self.resetKey) as? Date) ?? .distantPast }
    private var resetCheckedAt = Date.distantPast

    /// Settings → Reset Playback Positions: every file starts from the top next time, here and on the other devices.
    func resetAll() {
        let now = Date.now
        marks = [:]
        sent = [:]
        UserDefaults.standard.set(now, forKey: Self.resetKey)
        save(force: true)
        ContinueWatching.shared.placesChanged()
        Task { await PositionCloud.store(Self.cloudResetKey, Mark(seconds: 0, when: now)) }
    }

    /// Another device's reset, read from iCloud at most once a minute: this device's older marks go too.
    private func adopt(cloudReset: PlayPositions.Mark?) {
        guard let when = cloudReset?.when, when > resetAt else { return }
        UserDefaults.standard.set(when, forKey: Self.resetKey)
        marks = marks.filter { $0.value.when > when }
        save(force: true)
    }

    /// Where `key` should start, in seconds (0 = the top): the newer of this device's mark and iCloud's — neither older
    /// than the last reset.
    func start(_ key: String) async -> Double {
        if Self.isSynced(key) {
            let checkReset = Date.now.timeIntervalSince(resetCheckedAt) > 60
            if checkReset { resetCheckedAt = .now }
            async let reset = checkReset ? PositionCloud.fetch(Self.cloudResetKey) : nil
            async let cloud = PositionCloud.fetch(key)
            let (r, c) = await (reset, cloud)
            adopt(cloudReset: r)
            var best = marks[key]
            if let c, c.when > resetAt, c.when > (best?.when ?? .distantPast) {
                best = c
                marks[key] = c
                save(force: true)
            }
            return best?.seconds ?? 0
        }
        return marks[key]?.seconds ?? 0
    }

    /// Another device's stopping point, if it is newer (WatchMarks.swift). True when it changed this device's.
    func adopt(_ key: String, _ mark: Mark) -> Bool {
        guard mark.when > resetAt, mark.when > (marks[key]?.when ?? .distantPast) else { return false }
        marks[key] = mark
        save(force: true)
        return true
    }

    /// Where `key` is now. `now` = paused, stopped or leaving the file: saved and sent to iCloud at once.
    func note(_ key: String, at seconds: Double, of duration: Double, now: Bool) {
        guard seconds.isFinite else { return }
        let nearEnd = duration.isFinite && duration > 0 && seconds > duration - Self.tail
        let startOver = seconds < Self.lead || nearEnd
        // REM  Played to the end — the watchlists let it go (A-041). Only library files; told once per stop, at the stop.
        if nearEnd, now, Self.isSynced(key) { PlayedMarks.shared.add(key); onFinished?(key) }
        // Uncheck After Playing (Settings → Advanced, PlaybackToggles.swift): stopped, paused or left once finished.
        if now, Self.isSynced(key) { PlaybackToggles.stopped(key, seconds: seconds, duration: duration) }
        // REM  While playing, "barely started" is not written — the player is still finding its place (a seek in flight).
        if startOver && !now { return }
        let mark = Mark(seconds: startOver ? 0 : seconds, when: .now)
        if !now, let old = marks[key], abs(old.seconds - mark.seconds) < 1 { return }
        marks[key] = mark
        save(force: now)
        if now { PlayedMarks.shared.placesChanged(); ContinueWatching.shared.placesChanged() }
        guard Self.isSynced(key) else { return }
        if !now, let last = sent[key], Date.now.timeIntervalSince(last) < Self.cloudEvery { return }
        sent[key] = .now
        Task { await PositionCloud.store(key, mark) }
    }

    /// A file moved or renamed: its mark goes with it, here and in iCloud.
    func moved(from old: String, to new: String) {
        let local = marks.removeValue(forKey: old)
        if let local { marks[new] = local; save(force: true) }
        guard Self.isSynced(old), Self.isSynced(new) else { return }
        ContinueWatching.shared.moved(from: old, to: new)
        Task {
            guard let mark = await PositionCloud.fetch(old) ?? local else { return }
            await PositionCloud.store(new, mark)
            await PositionCloud.remove(old)
        }
    }

    private func save(force: Bool) {
        guard force || Date.now.timeIntervalSince(savedAt) >= Self.saveEvery else { return }
        savedAt = .now
        if marks.count > Self.keep {
            let newest = marks.sorted { $0.value.when > $1.value.when }.prefix(Self.keep)
            marks = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(marks) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
    }
}

extension PlayPositions {
    /// A mark's name for a file played by its address: on the Mac its place in the library (shared with every device),
    /// otherwise its full path (this device only).
    static func key(_ url: URL) -> String {
        #if os(macOS)
        if LyceumPlace.isInside(url) { return LyceumPlace.relative(url) }
        if let inside = LibraryCatalog.shared.libraryPath(url) { return inside }
        #endif
        return url.standardizedFileURL.path
    }
}

// MARK: - One player's marks

/// Watches one AVPlayer and keeps the mark for whatever file it has: every second while it plays, at once when it pauses.
@MainActor
final class PositionKeeper {
    private weak var player: AVPlayer?
    /// The file being kept — nil between files.
    private var key: String?
    private var timeWatch: Any?
    private var pauseWatch: NSKeyValueObservation?

    init(_ player: AVPlayer) {
        self.player = player
        timeWatch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.note(now: false) }
        }
        pauseWatch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in self?.pausedCheck() }
        }
    }

    /// Before the player changes file or stops: the mark for what it had, saved and sent now. Then it keeps nothing.
    func leave() {
        note(now: true)
        key = nil
    }

    /// After `item` is loaded: seeks to this device's mark for `key` at once, then to iCloud's if that is newer and
    /// elsewhere, then keeps the mark. Does nothing more if the player has moved on to another file meanwhile.
    /// `touch: false` — kept, but not listed in Recently Viewed (a music-over-video screensaver, E-012.1).
    func resume(_ key: String, for item: AVPlayerItem, touch: Bool = true) async {
        guard let player, player.currentItem === item else { return }
        if touch { PlayPositions.shared.touch(key) }
        let here = PlayPositions.shared.local(key)
        if here > 0 { player.seek(to: CMTime(seconds: here, preferredTimescale: 600), completionHandler: { _ in }) }
        let best = await PlayPositions.shared.start(key)
        guard player.currentItem === item else { return }
        if abs(best - here) > 1 { await player.seek(to: CMTime(seconds: best, preferredTimescale: 600)) }
        guard player.currentItem === item else { return }
        self.key = key
    }

    private func pausedCheck() {
        if player?.timeControlStatus == .paused { note(now: true) }
    }

    private func note(now: Bool) {
        guard let key, let player, player.currentItem != nil else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        PlayPositions.shared.note(key, at: player.currentTime().seconds, of: duration, now: now)
    }
}

// MARK: - iCloud

/// One record per file in the private database — encrypted, read by this user's own devices only.
nonisolated enum PositionCloud {
    private static var database: CKDatabase { LibraryCloud.container.privateCloudDatabase }
    /// iCloud is given this long before a file starts from this device's own mark.
    private static let wait: TimeInterval = 2

    // REM  A path can be long and hold any character; a record's name cannot. The name is the path's SHA-256.
    private static func id(_ key: String) -> CKRecord.ID {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return CKRecord.ID(recordName: "position-" + hash)
    }

    /// The mark in iCloud — nil if there is none, iCloud cannot be reached, or it took longer than `wait`.
    static func fetch(_ key: String) async -> PlayPositions.Mark? {
        await withCheckedContinuation { (done: CheckedContinuation<PlayPositions.Mark?, Never>) in
            let once = PositionOnce()
            func finish(_ mark: PlayPositions.Mark?) { if once.first() { done.resume(returning: mark) } }
            database.fetch(withRecordID: id(key)) { record, _ in
                guard let record,
                      let seconds = record.encryptedValues["seconds"] as? Double,
                      let when = record.encryptedValues["when"] as? Date else { finish(nil); return }
                finish(PlayPositions.Mark(seconds: seconds, when: when))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + wait) { finish(nil) }
        }
    }

    /// Many marks at once, by key. Nil when iCloud could not be asked; a key with no record is simply not there.
    static func fetchAll(_ keys: [String]) async -> [String: PlayPositions.Mark]? {
        var found: [String: PlayPositions.Mark] = [:]
        var rest = keys[...]
        while !rest.isEmpty {
            let some = rest.prefix(200)
            rest = rest.dropFirst(200)
            let names = Dictionary(some.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
            guard let answers = try? await database.records(for: Array(names.keys)) else { return nil }
            for (id, answer) in answers {
                switch answer {
                case .success(let record):
                    if let key = names[id], let seconds = record.encryptedValues["seconds"] as? Double,
                       let when = record.encryptedValues["when"] as? Date { found[key] = PlayPositions.Mark(seconds: seconds, when: when) }
                case .failure(let error):
                    // "No such record" is an answer; anything else means this round knows nothing.
                    if (error as? CKError)?.code != .unknownItem { return nil }
                }
            }
        }
        return found
    }

    /// Saves the mark. Errors — no iCloud account, offline — are dropped; this device's own mark still stands.
    static func store(_ key: String, _ mark: PlayPositions.Mark, path: String? = nil) async {
        let record = CKRecord(recordType: "PlayPosition", recordID: id(key))
        record.encryptedValues["path"] = path ?? key
        record.encryptedValues["seconds"] = mark.seconds
        record.encryptedValues["when"] = mark.when
        _ = try? await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
    }

    /// A reserved record's words (ContinueWatching.swift) — "" when there is no such record, nil when iCloud could not be asked.
    static func fetchText(_ key: String) async -> String? {
        do { return try await database.record(for: id(key)).encryptedValues["path"] as? String ?? "" }
        catch { return (error as? CKError)?.code == .unknownItem ? "" : nil }
    }

    static func storeText(_ key: String, _ text: String) async {
        await store(key, PlayPositions.Mark(seconds: 0, when: .now), path: text)
    }

    static func remove(_ key: String) async {
        _ = try? await database.modifyRecords(saving: [], deleting: [id(key)])
    }
}

// MARK: - Settings button

/// Settings → Reset Playback Positions, on the Mac, iPhone, iPad and TV.
// REM  ASKS FIRST — unlike Clear Recently Viewed (nothing lost there), a reset loses every saved spot on every device and
// REM  cannot be undone, so one confirmation stands between the press and the reset.
struct ResetPositionsButton: View {
    /// What it does, for its (i) on Mac, iPhone and iPad.
    static let explained = "Every video and song forgets where you stopped and starts from the beginning next time — on this device and, through iCloud, on your other devices. A file you play afterward remembers its new spot as usual."
    @State private var asking = false
    @State private var done = false

    var body: some View {
        Button(done ? "Playback Positions Reset" : "Reset Playback Positions…") { asking = true }
            .disabled(done)
            .accessibilityLabel("Reset positions")
            .confirmationDialog("Reset playback positions?", isPresented: $asking, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    PlayPositions.shared.resetAll()
                    done = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every video and song starts from the beginning next time, on all your devices. Your files and Recently Viewed stay as they are.")
            }
    }
}

nonisolated final class PositionOnce: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()
    func first() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}
