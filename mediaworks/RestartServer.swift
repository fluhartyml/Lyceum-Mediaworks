//
//  RestartServer.swift
//  mediaworks
//
//  Line 044: a button in Settings, on every device, that closes and reopens Mediaworks on the Mac that serves the library,
//  so an update can go in. The Mac's half is MorningRestart.restart; from Terminal it is Scripts/restart-server.sh.
//  Line 048: both builds under the button, and whether the update took once the server is back.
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

/// One server's button, its warning, both builds, and what came of the press.
// REM  LINE 048 (his note 2026-12-10 07:34: "Should it show you are usinx X build server lab b is using y build?", and at 10:01:
// REM  "the location around the button to initiate the reset so you dont have to go looking, its all in one place and it
// REM  would let you know if you ha[ve to restart again]"). So both build numbers sit under the button, and after a press the
// REM  row keeps asking the server until it is back, then says whether the update took. No more going to the Mac's Status page.
struct RestartServerRow: View {
    let mac: String
    /// False when that Mac runs a build from before this button.
    let understands: Bool
    /// The server's build as last heard — nil when it never said (older than 176) or this row is this Mac itself.
    var serverBuild: Int? = nil
    /// True for this Mac's own row: it quits with the press, so there is nothing to watch for.
    var isThisMac = false
    let ask: () async -> RestartReply?
    /// Reads the server's build afresh; nil = no answer (it is closed, or out of reach).
    var probe: (() async -> Int?)? = nil

    @State private var asking = false
    @State private var result: String?

    private var mine: Int { Int(BuildStamp.number) ?? 0 }

    var body: some View {
        Button {
            asking = true
            result = nil
            Task {
                guard let reply = await ask() else {
                    result = "\(mac) can’t be reached, so it was not restarted."
                    asking = false
                    return
                }
                result = reply.sentence
                asking = false
                if let probe, !isThisMac { result = await Self.watch(mac: mac, before: serverBuild, mine: mine, minutes: reply.minutes, probe: probe) }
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
        Text(Self.builds(here: Self.thisDevice, mine: mine, mac: mac, server: isThisMac ? nil : serverBuild, isThisMac: isThisMac))
            .font(.lyceumBody)
            .monospacedDigit()
            .accessibilityIdentifier("restartBuilds")
        if asking || result != nil {
            Text(result ?? "Asking \(mac)…").accessibilityIdentifier("restartResult")
        }
    }

    // REM  APPLE TV: ONE MAC PER LINE — his word 2026-12-11, at his TV: "it should have a carrage return here and on the next
    // REM  line say homelab b build 364". The other devices keep the dot.
    // REM  Amber 05.004 (LOCKED, Michael Dec 13): "you need to lock it in with those directives" — under Restart Server, two separate
    // REM  lines, "This iPhone: Build NNN" then "HomeLAB B: Build NNN", no dot joining them, so neither wraps mid-phrase. Every device now.
    /// Between this device's build and the server's: a new line.
    static let between = "\n"

    /// "This iPhone: Build 352" on one line, "HomeLAB B: Build 350" on the next.
    static func builds(here: String, mine: Int, mac: String, server: Int?, isThisMac: Bool) -> String {
        if isThisMac { return "\(here): Build \(mine)" }
        return "\(here): Build \(mine)\(between)\(mac): " + (server.map { "Build \($0)" } ?? "build not known")
    }

    /// What the row says once the server is back.
    static func outcome(mac: String, before: Int?, after: Int, mine: Int) -> String {
        if let before, after > before { return "\(mac) updated to \(after)." }
        if after < mine { return "\(mac) is still on \(after). Restart again once TestFlight has the update." }
        return "\(mac) is back, on build \(after)."
    }

    // REM  WATCHING IT COME BACK: the Mac answers the press, then quits a moment later, so an answer right after the press is
    // REM  still the old copy. "Back" = an answer after at least one silence, or a new build number. The Mac stays closed at
    // REM  least a minute (MorningRestart.shortWait), and every probe gives up within seconds, so the silence is always seen.
    // REM  The watch ends a couple of minutes after the longest wait the Mac gave, and says so rather than going quiet.
    static func watch(mac: String, before: Int?, mine: Int, minutes: Int, probe: () async -> Int?) async -> String {
        let deadline = Date.now.addingTimeInterval(Double(minutes * 60 + 120))
        var wentQuiet = false
        try? await Task.sleep(for: .seconds(5))
        while Date.now < deadline {
            if let now = await probe() {
                if wentQuiet || (before.map { now != $0 } ?? false) { return outcome(mac: mac, before: before, after: now, mine: mine) }
            } else {
                wentQuiet = true
            }
            try? await Task.sleep(for: .seconds(5))
        }
        return "\(mac) has not answered since the restart. It may still be waiting for the update."
    }

    static var thisDevice: String {
        #if os(macOS)
        "This Mac"
        #elseif os(tvOS)
        "This Apple TV"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone"
        #endif
    }
}

/// Only the build out of a library answer: the rest of the listing is not needed to watch a restart.
nonisolated struct ServerBuildOnly: Decodable {
    var serverBuild: String?
    var number: Int? { serverBuild?.split(separator: " ").first.flatMap { Int($0) } }
    static func number(in data: Data) -> Int? { (try? JSONDecoder().decode(ServerBuildOnly.self, from: data))?.number }
}

struct RestartServerSection: View {
    #if os(macOS)
    private var partner: LibraryPartner { .shared }
    #else
    @Environment(MacLibrary.self) private var library: MacLibrary?
    #endif

    private static let info = "Closes Mediaworks on the Mac that serves your library, gives TestFlight time to install an update, and opens it again. It opens as soon as the update is in, or when the time runs out. Under the button you see this device’s build and the server’s, and after a restart whether the update arrived."

    var body: some View {
        #if os(macOS)
        let others = partner.servers.filter { $0 != partner.me }.sorted()
        if partner.thisMacServes || !others.isEmpty {
            Section {
                if partner.thisMacServes {
                    RestartServerRow(mac: partner.me, understands: true, isThisMac: true) { MorningRestart.restart(askedBy: partner.me) }
                }
                ForEach(others, id: \.self) { name in
                    RestartServerRow(mac: name, understands: Self.understands(partner.snapshots[name]?.serverBuild),
                                     serverBuild: Self.number(partner.snapshots[name]?.serverBuild)) {
                        await partner.ask(CacheRequest(op: .restartServer, device: partner.me), to: name).flatMap(Self.reply)
                    } probe: {
                        await partner.ask(CacheRequest(op: .getOwn, device: partner.me), to: name).flatMap(ServerBuildOnly.number)
                    }
                }
            } header: {
                InfoHeader("Server", info: Self.info)
            }
        }
        #else
        // REM  Amber 05.021 LOCKED, Michael Dec 17: connection status, last sync time and build info live in this Server section now,
        // REM  moved off the bottom of the Media tab. Shown even before a library copy is here, so the status can say so.
        if let snapshot = library?.snapshot {
            Section {
                ServerConnectionRows(library: library)
                RestartServerRow(mac: snapshot.macName, understands: Self.understands(snapshot.serverBuild),
                                 serverBuild: Self.number(snapshot.serverBuild)) {
                    await MacLibrary.ask(CacheRequest(op: .restartServer, device: MacLibrary.deviceName)).flatMap(Self.reply)
                } probe: {
                    await MacLibrary.ask(CacheRequest(op: .get)).flatMap(ServerBuildOnly.number)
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
        } else {
            Section {
                ServerConnectionRows(library: library)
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

    private static func number(_ build: String?) -> Int? { build?.split(separator: " ").first.flatMap { Int($0) } }

    private static func understands(_ build: String?) -> Bool { (number(build) ?? 0) >= LibraryCache.restartBuild }

    private static func reply(_ data: Data) -> RestartReply? { try? JSONDecoder().decode(RestartReply.self, from: data) }
}

#if !os(macOS)
/// Amber 05.021 (locked Dec 17): connection status, last sync time and build info, moved here from the bottom of the Media tab.
/// Each fact is its own row with the name above the value only when the text is large, so nothing squeezes into a narrow column.
struct ServerConnectionRows: View {
    let library: MacLibrary?

    private var connection: String {
        guard let library, let snapshot = library.snapshot else { return "No library from your Mac yet" }
        if library.fromCloud { return "From iCloud — \(snapshot.macName) is out of reach" }
        if library.heard == nil { return "Saved copy from \(snapshot.macName)" }
        return "Connected to \(snapshot.macName)"
    }

    private var lastSync: String {
        library?.snapshot?.made.formatted(date: .abbreviated, time: .shortened) ?? "Not yet"
    }

    var body: some View {
        ServerFactRow(name: "Connection", value: connection, identifier: "serverConnection")
        ServerFactRow(name: "Last Sync", value: lastSync, identifier: "serverLastSync")
        #if DEBUG || TESTFLIGHT
        // REM  The Dec 13 rule (05.016): build info only in development and TestFlight builds, never in the App Store build.
        ServerFactRow(name: "Build", value: "\(BuildStamp.number) · \(BuildStamp.commit)", identifier: "serverBuildInfo")
        #endif
        if let library, !library.pending.isEmpty {
            let n = library.pending.count
            ServerFactRow(name: "Changes", value: "\(n) change\(n == 1 ? "" : "s") waiting for your Mac", identifier: "serverPending")
        }
    }
}

private struct ServerFactRow: View {
    let name: String
    let value: String
    let identifier: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.secondary)
                    Text(value)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(name)
                    Spacer(minLength: 12)
                    Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
        }
        .font(.lyceumBody)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
#endif
