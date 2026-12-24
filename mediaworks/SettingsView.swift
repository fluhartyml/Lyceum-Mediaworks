// REM  Not on Apple TV (no web pages, Quick Look or file panes there) — the TV has its own screen (TVHome).
#if !os(tvOS)
//
//  SettingsView.swift
//  mediaworks
//
//  App settings. Mac: Lyceum Mediaworks → Settings… (⌘,). iPhone and iPad: the gear button.
//  Michael: "it needs a settings drop down menu and you should be able to set the library
//  parent folder."
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var choosingFolder = false
    @AppStorage("instantDelete") private var instantDelete = false
    @AppStorage("paneButtonLabels") private var paneButtonLabels = false
    @AppStorage("hoverHelpOn") private var hoverHelpOn = true
    @AppStorage("morningRestartOn") private var morningRestart = true
    @AppStorage("fillScreenOnOpen") private var fillScreenOnOpen = false
    @AppStorage("librarySource") private var sourceRaw = ""
    /// Only This iPhone/iPad (004.1) — never true on the Mac or Apple TV.
    private var deviceOnly: Bool { sourceRaw == "device" }

    var body: some View {
        Form {
            #if os(iOS)
            // REM  WHERE MEDIAWORKS LOOKS — amber 004.1 (MyVideos.swift). In Only This Device the Mac sections hide: showing
            // REM  them would start the network search that mode promises not to make.
            LibrarySourceSection()
            // REM  MODULES — amber 2026-12-08 line 003 (Modules.swift). The iPad uses Apple's own Edit in its sidebar instead.
            if !deviceOnly, UIDevice.current.userInterfaceIdiom == .phone {
                Section { NavigationLink("Modules") { ModulesSettingsView() }.accessibilityIdentifier("modules") }
            }
            if !deviceOnly { IconBadgeSection() }
            #endif
            #if !os(macOS)
            if !deviceOnly {
            // REM  WHICH MAC — his ask, 2026-10-11 (MacFinder.swift).
            MacPickerSection()
            #if os(iOS)
            // REM  SYNC TO THIS DEVICE — moved here from the Library, his word 2026-10-21 (LibraryFromMac.swift).
            DeviceSyncSettingsSection()
            #endif
            }
            // REM  ADVANCED — his words 2026-12-09: "settings could have a 'power users' section" · "advanced is mac power users is PC :)"
            // REM  · "simple by default". Sorting, Music Over Video, Relay Imports, Local Network, Restart Server, Reset Playback
            // REM  Positions and the pane labels moved there (PhoneAdvancedSettings, below). The Mac's Settings are unchanged.
            Section { NavigationLink("Advanced") { PhoneAdvancedSettings(deviceOnly: deviceOnly) }.font(.lyceumBody).accessibilityIdentifier("advanced") }
            #endif
            // REM  BUFFER BEFORE PLAYING — his word 2026-11-09: "let the user pick the extra buffer time in settings 'if
            // REM  buffering issues'" (StartBuffer.swift).
            Section {
                StartBufferPicker()
                #if !os(macOS)
                NoBlackBarsToggle()
                #endif
                #if os(macOS)
                // REM  RESET PLAYBACK POSITIONS — his yes 2026-11-16 (PlayPositions.resetAll). iPhone and iPad: in Advanced.
                ResetPositionsButton()
                    .info(ResetPositionsButton.explained)
                #endif
            } header: {
                Text("Playback").font(.lyceumHeadline)
            }
            // REM  DELETING is the Mac's alone now. The iPhone's and iPad's Instant Delete only skipped a second question, and that
            // REM  question is gone (his word 2026-12-09: "asks a redundand are you sure").
            #if os(macOS)
            // REM  ADVANCED — the Mac's Settings have no Advanced page, so the two playback toggles sit in an Advanced section here
            // REM  (his "lets add those toggles", Dec 24, 2026; PlaybackToggles.swift).
            Section {
                PlaybackToggleRows()
            } header: {
                Text("Advanced").font(.lyceumHeadline)
            }
            Section {
                Toggle("Delete instantly (skip the 30-day Trash)", isOn: $instantDelete)
                    .font(.lyceumBody)
                    .info("On — a deleted file is gone at once and cannot be recovered.\n\nOff — it waits 30 days in the library's own Trash, then is removed.")
            } header: {
                Text("Deleting").font(.lyceumHeadline)
            }
            #endif

            // REM  HIS ASK, 2026-10-08: "can the glyphs with text be a setting?" — labels under the pane buttons
            // REM  (small; exempt from the 18-point minimum by his word: "the text may be exempt from the 18 point
            // REM  minimum esp id the hover text is at 18 points and is turned on") — and hover help at 18 points.
            #if os(macOS)
            Section {
                Toggle("Show labels under the pane buttons", isOn: $paneButtonLabels)
                    .info("Small words under each icon in Commander's panes.")
                Toggle("Show hover help (18 point)", isOn: $hoverHelpOn)
                    .info("When the pointer rests on a button, an 18-point note says what it is and does.")
            } header: {
                Text("Buttons & Help").font(.lyceumHeadline)
            }
            #endif

            #if os(macOS)
            // REM  THE IMPORT DRIVE (I01 / I01a / 026b) — LibraryIntake.swift.
            IntakeSettingsSection()
            // REM  SUBSCRIPTIONS — the folder another tool fills; his ask 2026-12-07 (Subscriptions.swift).
            SubscriptionsSettingsSection()
            // REM  YOUTUBE PLAYLISTS — line 055, where each playlist goes (YouTubePlaylists.swift).
            YouTubePlaylistsSection()
            // REM  SMART TVs (DLNA, 017 / 018) — DLNAServer.swift.
            DLNASettingsSection()
            // REM  MEDIAWORKS MACHINES + THE BUFFER (N16–N20) — MediaworksMachines.swift.
            MachinesSettingsSection()
            // REM  WHO MAY SEND FILES TO THIS MAC (Send to Server) — SendToServer.swift.
            SendersSettingsSection()
            // REM  THE 5 AM RESTART — his "update or recycle lab b at 5 in the morning", 2026-11-03 (MorningRestart.swift).
            Section {
                // REM  Check first, restart only if needed — his ask 2026-11-08 (MorningRestart.check).
                Toggle("Check at 5 AM, restart if needed", isOn: $morningRestart)
                    .font(.lyceumBody)
                    .info("On — when this Mac serves your library, each morning between 5 and 7 AM, while nothing is playing, importing, transcoding or syncing, it checks that deletes still reach the drive, the server still answers, and this Mac isn't on an older build than a device it serves. Only if something fails does it quit and reopen itself. When it's behind, it closes so TestFlight can install the update, and opens again as soon as the update is in, or after 5 minutes.\n\nOff — no check and no restart; it keeps running until you quit it.")
            } header: {
                Text("Daily Restart").font(.lyceumHeadline)
            }
            // REM  RESTART SERVER — line 044 (RestartServer.swift).
            RestartServerSection()
            // REM  FILL THE SCREEN — his ask 2026-11-11 21:3x for Lab B: "fill not full" (FillScreenOnLaunch.swift). Off by default, per Mac.
            Section {
                Toggle("Fill the screen when it opens", isOn: $fillScreenOnOpen)
                    .font(.lyceumBody)
                    .info("On — each time Mediaworks opens on this Mac, its main window fills the screen, with the menu bar and Dock still showing. If you resize it, it fills again the next time it opens.\n\nOff — the window opens the way you last left it.")
            } header: {
                Text("Window").font(.lyceumHeadline)
            }
            #endif
            Section {
                LabeledContent("Library folder") {
                    Text(library.root?.path ?? "None chosen")
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }
                Button { choosingFolder = true } label: { Text("Change Library Folder…").font(.lyceumBody) }
                    .font(.lyceumBody)
                    .controlSize(.large)
                    .info("The parent folder that houses your media library — on this device, a drive, or a network share. This points Mediaworks at a different one.")
            } header: {
                Text("Library").font(.lyceumHeadline)
            }
        }
        .font(.lyceumBody)
        .formStyle(.grouped)
        #if os(macOS)
        // REM  The Settings window's minimum size. On iPhone a 560-point minimum pushed every row off both edges.
        .frame(minWidth: 560, minHeight: 420)
        #endif
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.choose(url) }
        }
    }
}

#if os(iOS)
/// Settings → Advanced on iPhone and iPad: the power-user choices (his 2026-12-09 "power users" section).
private struct PhoneAdvancedSettings: View {
    let deviceOnly: Bool
    @AppStorage("paneButtonLabels") private var paneButtonLabels = false

    var body: some View {
        Form {
            Section { AdvancedNavigationToggle() } header: { Text("Navigation").font(.lyceumHeadline) }
            // REM  SORTING — on the Mac it is its own Settings tab; here it is a page of its own.
            Section {
                NavigationLink("Sorting") { SortingSettingsView().navigationTitle("Sorting") }
                // REM  E-012.1 — on the Mac it is its own Settings tab; here it is a page, like Sorting.
                NavigationLink("Music Over Video") { MusicOverVideoSettings().navigationTitle("Music Over Video") }
            }
            if !deviceOnly {
                // REM  RELAY IMPORTS — his idea, 2026-10-17: "it uses the iphone as the 'media file cloud'".
                RelaySettingsSection()
                // REM  LOCAL NETWORK — amber 001.13 / 002.2, 2026-11-07 (MacFinder.swift).
                LocalNetworkSection()
                // REM  RESTART SERVER — line 044 (RestartServer.swift).
                RestartServerSection()
            }
            Section {
                // REM  UNCHECK AFTER PLAYING / THUMBS UP WHEN PLAYED 100% — his "lets add those toggles", Dec 24, 2026 (PlaybackToggles.swift).
                PlaybackToggleRows()
                // REM  RESET PLAYBACK POSITIONS — his yes 2026-11-16 (PlayPositions.resetAll).
                ResetPositionsButton().info(ResetPositionsButton.explained)
            } header: { Text("Playback").font(.lyceumHeadline) }
            // REM  Labels under Commander's pane buttons (his 2026-10-08). Hover help is the Mac's: on iPhone and iPad a held or
            // REM  hovered button shows its help by itself, so that switch did nothing here.
            Section {
                Toggle("Show labels under the pane buttons", isOn: $paneButtonLabels)
                    .info("Small words under each icon in Commander's panes.")
            } header: { Text("Buttons").font(.lyceumHeadline) }
        }
        .font(.lyceumBody)
        .formStyle(.grouped)
        .navigationTitle("Advanced")
    }
}
#endif

#if os(iOS)
private struct RelaySettingsSection: View {
    @State private var relay = ImportRelay.shared
    var body: some View {
        Section {
            Toggle("Relay Imports From Your Mac", isOn: $relay.isOn)
                .info("While Mediaworks is open, this \(SyncSummarySection.device) copies the files your Mac is sending in and holds them until the master takes them — so a sleeping Mac does not hold up an import. It keeps 10 GB free on the \(SyncSummarySection.device).")
            if relay.isOn, !relay.status.isEmpty { Text(relay.status).foregroundStyle(.secondary) }
        } header: {
            Text("Imports").font(.lyceumHeadline)
        }
    }
}
#endif

#Preview {
    SettingsView()
        .environment(LibraryStore())
}
#endif
