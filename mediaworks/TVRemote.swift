//
//  TVRemote.swift
//  mediaworks
//
//  The iPhone as a remote for the Apple TV — what they say to each other, and the iPhone's side of it.
//
// REM  HIS DESIGN, 2026-10-10 (platforms 001 / 001a / 001c, LOCKED): the iPhone is a companion modelled on the Squeezebox
// REM  remote — "what i liked about it and miss was the remote control" — showing the poster or album art and the tags of
// REM  what is playing, with six buttons acting in real time (|< previous · << rewind · ■ stop · ▶︎/❚❚ · >> fast-forward ·
// REM  >| next) and 👍 / 👎. "the user can see on the tv": no picture and no scrubber on the phone.
// REM  The Apple TV announces "_lyceum-tv._tcp"; the phone sends one framed command per connection and gets back what the
// REM  TV is playing. 👍/👎 go to the MAC (the gatekeeper, 002b), not the TV.
//

// REM  AMBER 2026-12-08 LINE 011, locked by him: "your phone or ios device has TWO modes, companion remote and away from apple tv so
// REM  the device is the apple tv." PLAY ON picks one: this device, or an Apple TV by name. It stays on the last pick.
// REM  · Opening the app never starts anything on the TV. If the last TV can't be reached, it goes back to this device and says so.
// REM  · THE TV ASKS before a new device may control it (RemoteAccess). Asking what is playing stays open, for the Mac's Network page.
// REM  · WHICH TV: apps only see "Apple TV" as a TV's name (UIDevice.name since tvOS 16; all 97 lines of Lab B's Playback Log say it). So
// REM    the TV announces itself under the system's own network name, and the pick is kept by an id the TV makes once, never by name.
// REM  · No pairing screen: Apple only lets the Apple TV start one (DevicePairingView is not on tvOS). His yes the same day.
//

import Foundation
import Network
import Observation

nonisolated struct RemoteCommand: Codable, Sendable {
    enum Action: String, Codable, Sendable {
        case status, play, playPause, previous, rewind, stop, forward, next
        /// Asks to be allowed; changes nothing else.
        case connect
        /// `value` = a BehindSong: what plays behind a song on the TV.
        case behindSong
        /// The screensaver showing was moved or deleted: show another.
        case nextScreensaver
    }
    var action: Action
    /// For `play`: the file to start, and the files Next / Previous step through.
    var path: String?
    var queue: [String]?
    var shuffle: Bool?
    var value: String?
    /// Who is asking — the TV allows each device once.
    var device: String?
    var deviceName: String?
}

nonisolated struct RemoteState: Codable, Sendable, Equatable {
    enum Access: String, Codable, Sendable { case allowed, asking, refused }
    var tvName: String
    /// The file playing, relative to the library — nil when nothing is.
    var path: String?
    var isPlaying: Bool
    // Nil from an Apple TV older than line 011.
    var access: Access?
    var elapsed: Double?
    var duration: Double?
    var listening: Bool?
    var visualizer: String?
    /// The screensaver video behind the song, relative to the library.
    var screensaver: String?
    var behindSong: String?
    /// Line 050: the page the TV is on (TVPage.swift). Nil from an Apple TV older than 359.
    var page: TVPage?
    // REM  TMW.003 / TMW.005 (MediaWorks half): what is playing, for a remote that shows it (title and album art on Tally Matrix
    // REM  Clock). All optional, so older remotes and older players still read each other. isPlaying is the active-playback flag.
    /// The title of the file playing.
    var title: String? = nil
    var artist: String? = nil
    var album: String? = nil
    /// The album art or poster — the library's small picture (PNG).
    var artwork: Data? = nil
    /// True when what is playing is a song.
    var audio: Bool? = nil
}

nonisolated enum TVRemoteService {
    static let type = "_lyceum-tv._tcp"
    /// In the announcement's TXT record: the TV's own id, the same for as long as the app is installed.
    static let idKey = "id"
}

/// An Apple TV running Mediaworks, as Play On lists it.
nonisolated struct RemoteTV: Codable, Equatable, Identifiable, Sendable {
    /// Its name stands in for an id on an Apple TV older than line 011.
    var id: String
    var name: String
}

/// Which devices may control this Apple TV.
@MainActor
@Observable
final class RemoteAccess {
    static let shared = RemoteAccess()
    struct Asker: Equatable, Identifiable { var id: String; var name: String }
    private static let key = "remoteDevicesAllowed"

    /// Allowed devices, by their id.
    private(set) var allowed: [String: String]
    /// The device waiting for an answer on this TV.
    private(set) var asking: Asker?
    /// Said no to, until Mediaworks is opened again or the device asks anew.
    private var refused: Set<String> = []
    @ObservationIgnored private var waiting: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        allowed = (defaults.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
    }

    func state(_ device: String?) -> RemoteState.Access {
        guard let device else { return .refused }
        return allowed[device] != nil ? .allowed : asking?.id == device ? .asking : .refused
    }

    /// Runs `work` if the device is allowed; otherwise asks on the TV, and runs it after a yes.
    func request(_ command: RemoteCommand, _ work: @escaping () -> Void) {
        guard let id = command.device, !id.isEmpty else { return }
        if allowed[id] != nil { work(); return }
        // A no holds until the person picks this TV again; button presses alone never bring the question back.
        if refused.contains(id), command.action != .connect { return }
        guard asking == nil || asking?.id == id else { return }
        refused.remove(id)
        let name = (command.deviceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        asking = Asker(id: id, name: name.isEmpty ? "A device" : String(name.prefix(60)))
        waiting = work
    }

    func answer(_ yes: Bool) {
        guard let asker = asking else { return }
        let work = waiting
        asking = nil
        waiting = nil
        if yes { allowed[asker.id] = asker.name; save(); work?() } else { refused.insert(asker.id) }
    }

    func remove(_ id: String) { allowed[id] = nil; save() }
    private func save() { defaults.set(allowed, forKey: Self.key) }
}

#if os(iOS) || os(macOS)
#if os(iOS)
import UIKit
#endif

/// The iPhone's, iPad's and Mac's side: the Apple TVs on the home network, the one picked in Play On, and what it is playing.
// REM  THE MAC TOO — his ask, 2026-10-10 13:1x: "i want to press play from my mac or iphone to control the apple tv."
@MainActor
@Observable
final class TVRemote {
    static let shared = TVRemote()
    private static let pickKey = "playOn", idKey = "remoteDeviceID"

    /// Every Apple TV running Mediaworks on the network, by name.
    private(set) var tvs: [RemoteTV] = []
    /// The Apple TV in charge now; nil = this device plays.
    private(set) var picked: RemoteTV?
    /// Its name.
    var target: String? { picked?.name }
    /// The last pick, when it could not be reached.
    private(set) var missing: String?
    /// What the TV last said; nil until it answers.
    private(set) var state: RemoteState?

    @ObservationIgnored private var endpoints: [String: NWEndpoint] = [:]
    @ObservationIgnored private var lastAnswer = Date.now
    @ObservationIgnored private let defaults: UserDefaults
    /// How long a picked TV may be silent before this device takes over.
    static let patience: TimeInterval = 12

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        picked = defaults.data(forKey: Self.pickKey).flatMap { try? JSONDecoder().decode(RemoteTV.self, from: $0) }
    }

    var isAllowed: Bool { state?.access == .allowed }

    #if os(macOS)
    /// Why the Mac's Play on Apple TV buttons are off; nil when they work.
    var offReason: String? { isAllowed ? nil : "Play on Apple TV — pick the Apple TV in the Apple TV Remote window first (Window menu)" }
    #endif

    static var thisDevice: String {
        #if os(macOS)
        "This Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone"
        #endif
    }

    /// This device's own number for the TV's list, made once.
    private var id: String {
        if let id = defaults.string(forKey: Self.idKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Self.idKey)
        return id
    }

    private static var name: String {
        #if os(macOS)
        Host.current().localizedName ?? "A Mac"
        #else
        UIDevice.current.name
        #endif
    }

    /// Play On: an Apple TV, or nil for this device. Picking a TV only connects to it; nothing starts.
    func pick(_ tv: RemoteTV?) {
        picked = tv
        missing = nil
        state = nil
        lastAnswer = .now
        defaults.set(tv.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.pickKey)
        if tv != nil { act(.connect) }
    }

    /// The picked TV is gone: this device plays. The pick is remembered for the next time the app opens.
    func checkReach(now: Date = .now) {
        guard let target, now.timeIntervalSince(lastAnswer) > Self.patience else { return }
        missing = target
        picked = nil
        state = nil
    }

    /// The TVs on the network now. The picked one keeps its pick under a new name.
    func found(_ now: [RemoteTV]) {
        tvs = now.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let same = now.first(where: { $0.id == picked?.id }) { picked = same }
    }

    /// Watches for Apple TVs while the app is open, and asks the picked one what it is playing every few seconds.
    func keepWatching() async {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: TVRemoteService.type, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            MainActor.assumeIsolated {
                var endpoints: [String: NWEndpoint] = [:], tvs: [RemoteTV] = []
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }
                    // TMW.005: this device's own announcement (LocalRemote.swift) is not a player to pick.
                    if TVRemoteService.isOwn(result) { continue }
                    var id = name
                    if case let .bonjour(record) = result.metadata, let own = record[TVRemoteService.idKey], !own.isEmpty { id = own }
                    // The same TV on Wi-Fi and Ethernet is one TV.
                    if endpoints[id] == nil { tvs.append(RemoteTV(id: id, name: name)) }
                    endpoints[id] = result.endpoint
                }
                self.endpoints = endpoints
                self.found(tvs)
            }
        }
        browser.start(queue: .main)
        lastAnswer = .now
        while !Task.isCancelled {
            if picked != nil {
                await send(RemoteCommand(action: .status))
                checkReach()
            }
            try? await Task.sleep(for: .seconds(2))
        }
        browser.cancel()
    }

    /// Back from the background: the silence while away does not count against the TV.
    func wake() { lastAnswer = .now }

    /// Sends one command to the picked TV; it answers with what it is playing now.
    func send(_ command: RemoteCommand) async {
        guard let tv = picked?.id, let endpoint = endpoints[tv] else { return }
        var command = command
        command.device = id
        command.deviceName = Self.name
        guard let body = try? JSONEncoder().encode(command) else { return }
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.start(queue: .main)
        connection.send(content: Framing.frame(body), completion: .contentProcessed { _ in })
        // A TV that went to sleep leaves the connection hanging: give up, so the next look can run.
        let limit = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { connection.cancel() } }
        let answer: Data? = await withCheckedContinuation { done in
            Framing.read(connection) { data in done.resume(returning: data) }
        }
        limit.cancel()
        connection.cancel()
        // Another pick was made meanwhile: this answer is the old TV's.
        guard picked?.id == tv, let answer, let fresh = try? JSONDecoder().decode(RemoteState.self, from: answer) else { return }
        state = fresh
        lastAnswer = .now
    }

    func act(_ action: RemoteCommand.Action, value: String? = nil) { Task { await send(RemoteCommand(action: action, value: value)) } }

    func playOnTV(_ path: String, queue: [String], shuffle: Bool? = nil) {
        Task { await send(RemoteCommand(action: .play, path: path, queue: queue, shuffle: shuffle)) }
    }
}
#endif
