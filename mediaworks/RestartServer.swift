//
//  RestartServer.swift
//  mediaworks
//
//  Line 044: a button in Settings, on every device, that closes and reopens Mediaworks on the Mac that serves the library,
//  so an update can go in. The Mac's half is MorningRestart.restart; from Terminal it is Scripts/restart-server.sh.
//
// REM  HIS WORDS, 2026-12-08: "you and grok should have a kill switch or restart server button" and "the button only warns and
// REM  does not wait for yes no cancel because you initiated it on purpose so that is an implied yes". So the warning is always
// REM  there under the button, and a press restarts at once.
// REM  IT NEVER WAITS ITS TURN: unlike a delete, a restart the Mac did not get is dropped and said so. One that went out an
// REM  hour later would stop a video nobody meant to stop.
//

import SwiftUI

/// The Mac's answer to a restart request.
nonisolated struct RestartReply: Codable, Sendable {
    var mac: String
    /// The longest it stays closed, in minutes.
    var minutes: Int

    var sentence: String { "\(mac) is restarting. It opens again within \(minutes == 1 ? "a minute or two" : "about \(minutes) minutes")." }
}

/// One server's button, its warning, and what came of the press.
struct RestartServerRow: View {
    let mac: String
    /// False when that Mac runs a build from before this button.
    let understands: Bool
    let ask: () async -> RestartReply?

    @State private var asking = false
    @State private var result: String?

    var body: some View {
        Button {
            asking = true
            result = nil
            Task {
                result = await ask()?.sentence ?? "\(mac) can’t be reached, so it was not restarted."
                asking = false
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label("Restart Server", systemImage: "arrow.clockwise.circle")
                Text(understands ? "Anything playing from \(mac) stops." : "\(mac) needs build \(LibraryCache.restartBuild) or newer first.")
                    .font(.lyceumBody)
                    // A warning has to be readable: inside a button .secondary is a pale version of the accent color.
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
            }
        }
        .disabled(asking || !understands)
        .accessibilityLabel("Restart Server")
        .accessibilityHint("Anything playing from \(mac) stops.")
        .accessibilityIdentifier("restartServer")
        if asking || result != nil {
            Text(result ?? "Asking \(mac)…").accessibilityIdentifier("restartResult")
        }
    }
}

struct RestartServerSection: View {
    #if os(macOS)
    private var partner: LibraryPartner { .shared }
    #else
    @Environment(MacLibrary.self) private var library: MacLibrary?
    #endif

    private static let info = "Closes Mediaworks on the Mac that serves your library, gives TestFlight time to install an update, and opens it again. It opens as soon as the update is in, or when the time runs out. The Mac’s Status page says whether the update arrived."

    var body: some View {
        #if os(macOS)
        let others = partner.servers.filter { $0 != partner.me }.sorted()
        if partner.thisMacServes || !others.isEmpty {
            Section {
                if partner.thisMacServes {
                    RestartServerRow(mac: partner.me, understands: true) { MorningRestart.restart(askedBy: partner.me) }
                }
                ForEach(others, id: \.self) { name in
                    RestartServerRow(mac: name, understands: Self.understands(partner.snapshots[name]?.serverBuild)) {
                        await partner.ask(CacheRequest(op: .restartServer, device: partner.me), to: name).flatMap(Self.reply)
                    }
                }
            } header: {
                InfoHeader("Server", info: Self.info)
            }
        }
        #else
        if let snapshot = library?.snapshot {
            Section {
                RestartServerRow(mac: snapshot.macName, understands: Self.understands(snapshot.serverBuild)) {
                    await MacLibrary.ask(CacheRequest(op: .restartServer, device: MacLibrary.deviceName)).flatMap(Self.reply)
                }
                #if os(tvOS)
                InfoButton(Self.info)
                #endif
            } header: {
                #if os(tvOS)
                Text("Server")
                #else
                InfoHeader("Server", info: Self.info)
                #endif
            }
        }
        #endif
    }

    private static func understands(_ build: String?) -> Bool {
        (build?.split(separator: " ").first.flatMap { Int($0) } ?? 0) >= LibraryCache.restartBuild
    }

    private static func reply(_ data: Data) -> RestartReply? { try? JSONDecoder().decode(RestartReply.self, from: data) }
}
