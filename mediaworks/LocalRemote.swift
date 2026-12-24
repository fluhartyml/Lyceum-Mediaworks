//
//  LocalRemote.swift
//  mediaworks
//
//  Mac, iPhone and iPad announce themselves on the home network the way the Apple TV does ("_lyceum-tv._tcp"), so a remote
//  (the iPhone's Companion Remote, or later Tally Matrix Clock) can find and control whatever Mediaworks is playing here.
//

// REM  AMBER SHEET TMW.001 / TMW.003 / TMW.005 (Tally Matrix Clock + Lyceum MediaWorks, locked 2026-12-23), MediaWorks half only.
// REM  Michael, 2026-12-24: "Add them to media works but lets hold off untill you and i discuss tally matrix first."
// REM  · Same service, same framed RemoteCommand / RemoteState, same one-time per-device approval (RemoteAccess) as the Apple TV.
// REM  · Active playback: `isPlaying` is true only while this device's own player is really playing. Open but idle, paused, or
// REM    stopped reports isPlaying false, so merely having Mediaworks open never counts as the active player. `path` nil = stopped.
// REM  · Title, artist, album and the album art (the library's small picture) ride along as new optional RemoteState fields; an
// REM    older remote that does not know them ignores them.
// REM  · An iPhone in Companion Remote mode (line 011) plays on the Apple TV, so nothing plays here and it reports not playing.
// REM  · This device's own announcement carries its id; TVRemote and AppleTVWatch leave it out, so no device lists or picks itself.

import Foundation
import Network
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

extension RemoteState {
    /// True only while this device's own player is playing (same as `isPlaying`, named for "active playback wins").
    var activePlayback: Bool { isPlaying && path != nil }
}

#if os(iOS) || os(macOS)

extension TVRemoteService {
    /// This device's own id in the announcement's TXT record, the same key and store as the Apple TV's ("remoteTVID").
    static var ownID: String {
        let defaults = UserDefaults.standard, key = "remoteTVID"
        if let id = defaults.string(forKey: key) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: key)
        return id
    }

    /// This device's own announcement, seen by its own browser.
    static func isOwn(_ result: NWBrowser.Result) -> Bool {
        if case let .bonjour(record) = result.metadata, let id = record[idKey] { return id == ownID }
        return false
    }
}

/// What is playing on this Mac, iPhone or iPad, and the buttons a remote can press.
@MainActor
final class LocalRemoteHost {
    static let shared = LocalRemoteHost()

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var networkName: String?
    #if os(macOS)
    @ObservationIgnored weak var mini: MiniPlayer?
    @ObservationIgnored weak var library: LibraryStore?
    /// Theater's player while Theater is on screen with a file.
    @ObservationIgnored weak var theaterPlayer: AVPlayer?
    /// Which player a remote last drove, while it is still loaded.
    @ObservationIgnored private weak var driven: AVPlayer?
    #else
    @ObservationIgnored private var phones: [WeakPhone] = []
    private struct WeakPhone { weak var player: PhonePlayer? }
    #endif

    /// Announces this device for remotes; each connection is one command and one answer, as on the Apple TV.
    func announce() {
        guard listener == nil, let listener = try? NWListener(using: .tcp) else { return }
        listener.service = NWListener.Service(type: TVRemoteService.type, txtRecord: NWTXTRecord([TVRemoteService.idKey: TVRemoteService.ownID]))
        listener.serviceRegistrationUpdateHandler = { change in
            MainActor.assumeIsolated { if case let .add(.service(name, _, _, _)) = change { self.networkName = name } }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            Framing.read(connection) { data in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let command = data.flatMap { try? JSONDecoder().decode(RemoteCommand.self, from: $0) }
                        // Line 011: only an allowed device controls this one. Asking what is playing is open to all.
                        if let command, command.action != .status { RemoteAccess.shared.request(command) { self.handle(command) } }
                        let reply = (try? JSONEncoder().encode(self.remoteState(for: command?.device))) ?? Data()
                        connection.send(content: Framing.frame(reply), completion: .contentProcessed { _ in connection.cancel() })
                    }
                }
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private var deviceName: String {
        if let networkName { return networkName }
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return UIDevice.current.name
        #endif
    }

    // MARK: The player a remote drives

    #if os(macOS)
    private enum Target { case theater(AVPlayer, URL), mini(MiniPlayer) }

    /// Theater if it is playing; otherwise the mini player if it is playing; otherwise whichever is loaded (Theater first,
    /// unless a remote last drove the mini player).
    private var target: Target? {
        let theater: Target? = {
            guard let p = theaterPlayer, p.currentItem != nil, let url = library?.nowPlaying else { return nil }
            return .theater(p, url)
        }()
        let miniTarget: Target? = (mini?.current != nil) ? mini.map { .mini($0) } : nil
        if case let .theater(p, _)? = theater, p.timeControlStatus != .paused { return theater }
        if case let .mini(m)? = miniTarget, m.isPlaying { return miniTarget }
        if case let .mini(m)? = miniTarget, driven === m.player { return miniTarget }
        return theater ?? miniTarget
    }

    private func remoteState(for device: String?) -> RemoteState {
        var state = RemoteState(tvName: deviceName, path: nil, isPlaying: false, access: RemoteAccess.shared.state(device))
        switch target {
        case let .theater(p, url)?:
            state.path = Self.path(url)
            state.isPlaying = p.timeControlStatus != .paused
            state.elapsed = Self.seconds(p.currentTime())
            state.duration = Self.seconds(p.currentItem?.duration)
            Self.describe(url, into: &state)
        case let .mini(m)?:
            guard let url = m.current else { break }
            state.path = Self.path(url)
            state.isPlaying = m.isPlaying
            state.elapsed = m.elapsed
            state.duration = m.duration
            Self.describe(url, into: &state)
        case nil: break
        }
        return state
    }

    private static func path(_ url: URL) -> String {
        LyceumPlace.isInside(url) ? LyceumPlace.relative(url) : url.path
    }

    private static func describe(_ url: URL, into state: inout RemoteState) {
        let file = LyceumPlace.isInside(url) ? LibraryCatalog.shared.snapshot?.file(at: LyceumPlace.relative(url)) : nil
        state.title = file?.info?.title ?? url.deletingPathExtension().lastPathComponent
        state.artist = file?.info?.artist ?? file?.info?.show
        state.album = file?.info?.album
        state.artwork = file?.info?.thumbnail
        state.audio = file.map { $0.kind == "audio" } ?? (UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false)
    }

    private func handle(_ command: RemoteCommand) {
        guard let target else {
            // Nothing loaded: Play starts what the mini player has cued.
            if command.action == .play || command.action == .playPause, let mini, mini.cued != nil { mini.playPause() }
            return
        }
        switch target {
        case let .theater(p, _):
            driven = p
            switch command.action {
            case .status, .connect, .behindSong, .nextScreensaver: break
            case .play: p.play()
            case .playPause: if p.timeControlStatus == .paused { p.play() } else { p.pause() }
            case .previous:
                if p.currentTime().seconds > 3 { p.seek(to: .zero) }
                else if let other = library?.theaterNeighbor(-1) { library?.nowPlaying = other } else { p.seek(to: .zero) }
            case .next: if let other = library?.theaterNeighbor(1) { library?.nowPlaying = other }
            case .rewind: skip(p, -10)
            case .forward: skip(p, 10)
            case .stop:
                p.pause()
                SystemNowPlaying.shared.clear(p)
                library?.nowPlaying = nil
            }
        case let .mini(m):
            driven = m.player
            switch command.action {
            case .status, .connect, .behindSong, .nextScreensaver: break
            case .play: if !m.isPlaying { m.playPause() }
            case .playPause: m.playPause()
            case .previous: m.seek(to: 0)
            case .next: m.next()
            case .rewind: m.seek(to: max(0, m.elapsed - 10))
            case .forward: m.seek(to: m.duration > 0 ? min(m.duration, m.elapsed + 10) : m.elapsed + 10)
            case .stop: m.remoteStop()
            }
        }
    }

    private func skip(_ p: AVPlayer, _ seconds: Double) {
        p.seek(to: CMTime(seconds: max(0, p.currentTime().seconds + seconds), preferredTimescale: 600))
    }
    #else
    func register(_ phone: PhonePlayer) {
        phones.removeAll { $0.player == nil }
        if !phones.contains(where: { $0.player === phone }) { phones.append(WeakPhone(player: phone)) }
    }

    /// The iPhone's player that is playing; otherwise one with a file loaded.
    private var phone: PhonePlayer? {
        let live = phones.compactMap(\.player)
        return live.first { $0.isPlaying && $0.current != nil } ?? live.first { $0.current != nil }
    }

    private func remoteState(for device: String?) -> RemoteState {
        var state = RemoteState(tvName: deviceName, path: nil, isPlaying: false, access: RemoteAccess.shared.state(device))
        guard let phone, let path = phone.current else { return state }
        state.path = path
        state.isPlaying = phone.isPlaying
        state.elapsed = Self.seconds(phone.player.currentTime())
        state.duration = Self.seconds(phone.player.currentItem?.duration)
        let file = phone.entry(path)
        state.title = file?.info?.title ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        state.artist = file?.info?.artist ?? file?.info?.show
        state.album = file?.info?.album
        state.artwork = file?.info?.thumbnail
        state.audio = phone.isSong
        return state
    }

    private func handle(_ command: RemoteCommand) {
        guard let phone, phone.current != nil else { return }
        switch command.action {
        case .status, .connect, .behindSong, .nextScreensaver: break
        case .play: if !phone.isPlaying { phone.togglePlay() }
        case .playPause: phone.togglePlay()
        case .previous: phone.previous()
        case .next: phone.next()
        case .rewind: phone.skip(-10)
        case .forward: phone.skip(10)
        case .stop: phone.stop()
        }
    }
    #endif

    private static func seconds(_ time: CMTime?) -> Double? {
        guard let s = time?.seconds, s.isFinite else { return nil }
        return s
    }
}

/// The question when a new device wants to control this Mac, iPhone or iPad — the Apple TV's question (line 011).
struct LocalRemoteQuestion: ViewModifier {
    @State private var access = RemoteAccess.shared

    func body(content: Content) -> some View {
        content.alert("Allow “\(access.asking?.name ?? "")” to control this \(Self.device)?",
                      isPresented: Binding(get: { access.asking != nil }, set: { _ in })) {
            Button("Allow") { access.answer(true) }
            Button("Don't Allow", role: .cancel) { access.answer(false) }
        } message: {
            Text("It can play, pause and change what's playing in Mediaworks.")
        }
    }

    private static var device: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}
#endif
