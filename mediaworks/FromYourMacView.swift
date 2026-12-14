//
//  FromYourMacView.swift
//  mediaworks
//
//  iPhone and iPad: the library comes from the Mac. They never ask for a folder.
//
// REM  HIS RULING, 2026-10-10 (Workshop/Lyceum-Mediaworks-iOS-AppleTV-DRAFT-2026-10-10.html, line 002, LOCKED):
// REM  "i ran across and opened the mediaworks app on my iphone this morning and it was asking me to select a folder
// REM  for my media library. i dont want any other app besides the mac app to ask that, i want the mac app to be the
// REM  source of truth for the library." The Mac keeps a cached copy of the library; the iPhone, iPad and Apple TV
// REM  read it — from the Mac over the home network when it is reachable, otherwise from iCloud (line 002a).
// REM  Until the first copy arrives, this screen says where the library comes from instead of asking for a folder.
//

// REM  iPhone, iPad and Apple TV only — the Mac keeps the library and never shows this screen (001.13 uses MacFinder, not on Mac).
#if !os(macOS)
import SwiftUI

struct FromYourMacView: View {
    /// Looks for the Mac now — the Check Now button.
    var checkNow: () -> Void = {}
    @State private var finder = MacFinder.shared
    @Environment(\.scenePhase) private var scenePhase

    // REM  Amber 05.016 (4) LOCKED, Michael Dec 13: the title runs under the clock and "Version 1.0 · Build" was cut off. A standard
    // REM  scroll view keeps the screen inside the safe area (the title sits below the clock) and still centers it when it all fits;
    // REM  the version and build are one line that wraps whole, the commit and date a second line.
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content.frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // Back from the Settings app: search again, so turning Local Network on shows up at once.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, finder.localNetworkOff { finder.lookAgain() }
        }
    }

    private var content: some View {
        VStack(spacing: 20) {
            Image(systemName: "macbook.and.iphone")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Your Library Comes From Your Mac")
                .font(.lyceumTitle)
                .multilineTextAlignment(.center)
            Text("Lyceum Mediaworks on your Mac keeps the library. This \(Self.device) shows the same library over your home network, or from iCloud when you are away.")
                .font(.lyceumBody)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Self.textWidth)
            // REM  LOCAL NETWORK OFF — amber 001.13, his word 2026-11-06: "when Local Network is off, the empty library says
            // REM  why and shows the same button." Shown only once the system has refused the search (MacFinder.swift);
            // REM  otherwise the screen says what to do and keeps looking.
            if finder.localNetworkOff {
                Text("Local Network is off for Lyceum Mediaworks, so this \(Self.device) can't see your Mac. Apple won't ask again — turn it on in the Settings app.")
                    .font(.lyceumBody)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Self.textWidth)
                    .accessibilityIdentifier("localNetworkOffMessage")
                AccessLocalNetworkButton()
            } else {
                // REM  NOT A DEAD END — his report 2026-12-07 on the Apple TV (relayed by Grok): if the Mac isn't found, say plainly
                // REM  what to do and keep trying. Was only "Waiting for your Mac…". It names the Mac picked in Settings, because
                // REM  Mediaworks waits for that one and never switches to another by itself (MacFinder.swift).
                Text(status)
                    .font(.lyceumBody)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Self.textWidth)
                    .accessibilityIdentifier("macStatus")
                HStack(spacing: 16) {
                    ProgressView()
                    Text(found == nil ? "Still looking…" : "Loading…").font(.lyceumBody).foregroundStyle(.secondary)
                }
                Button("Check Now", systemImage: "arrow.clockwise") {
                    if finder.names.isEmpty { finder.lookAgain() }
                    checkNow()
                }
                .font(.lyceumBody)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("checkForMac")
            }
            VStack(spacing: 4) {
                Text("Version \(BuildStamp.version) · Build \(BuildStamp.number)")
                if BuildStamp.isStamped { Text("\(BuildStamp.commit) (\(BuildStamp.branch)) · built \(BuildStamp.built)") }
            }
            .font(.lyceumBody)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lyceumSelectable()
            .padding(.top, 24)
        }
        // REM  EVERY LINE WRAPS — the first simulator run cut the title, the sentence and the build line to one line
        // REM  with "…" (his rule: no truncation; a line runs on or returns).
        .fixedSize(horizontal: false, vertical: true)
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    /// The Mac the library will come from, once it is seen: the picked one, or any.
    private var found: String? {
        if let chosen = finder.chosen { return finder.names.contains(chosen) ? chosen : nil }
        return finder.names.first
    }

    private var status: String {
        if let found { return "Found \(found). Your library will show here in a moment." }
        guard let chosen = finder.chosen else {
            return "No Mac found yet. Open Mediaworks on your Mac and leave it open. Your library will show here by itself."
        }
        let wait = "\(chosen) isn't answering. Open Mediaworks on that Mac and leave it open. Your library will show here by itself."
        return finder.names.isEmpty ? wait : wait + " To use another Mac, go to Settings → Which Mac."
    }

    private static var textWidth: CGFloat {
        #if os(tvOS)
        1100
        #else
        560
        #endif
    }

    private static var device: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        "device"
        #endif
    }
}

#Preview {
    FromYourMacView()
}
#endif
