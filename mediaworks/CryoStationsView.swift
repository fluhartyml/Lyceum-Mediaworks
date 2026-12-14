//
//  CryoStationsView.swift
//  mediaworks
//
// REM  AMBER LINE 011.05 (locked 2026-12-10): CryoTunes' stations inside the Apple Music tab, on the same
// REM  AppleMusicScreen as any Apple Music pick — album art, no videos or visualizers (his yes 2026-12-11), no Tally Matrix clock. His word 2026-12-10: the tab stays "Apple Music" ("we dont own apple music"); this is a section in it.
// REM  Apple's standard parts only: a Section of NavigationLinks, then plain Lists — no homemade controls.

import SwiftUI

/// The "Listen To" section on the Apple Music page: one row per CryoTunes category.
struct CryoStationsSection: View {
    var body: some View {
        Section {
            ForEach(StationCategory.allCases, id: \.self) { category in
                NavigationLink {
                    CryoStationList(title: category.rawValue, groups: Self.groups(for: category))
                } label: {
                    Label(category.rawValue, systemImage: Self.symbol(for: category))
                }
                .accessibilityIdentifier("cryo-\(category.rawValue)")
            }
        } header: {
            // REM  Amber 05.011 (LOCKED, Michael Dec 12): "Remove the word cryotunes. That only has meaning to you and me not a regular user".
            // REM  A plain heading; your own playlist names, like "1999 - CryoTunes", stay as you named them.
            Text("Listen To").font(.lyceumHeadline)
        }
    }

    /// Popular Hits splits by decade; Sound Machine keeps CryoTunes' household sounds in their own group.
    static func groups(for category: StationCategory) -> [CryoStationList.Shelf] {
        switch category {
        case .billboard:
            let decades = BillboardDecade.allCases.map { CryoStationList.Shelf(title: $0.rawValue, stations: MusicStationOption.stations(for: $0)) }
            let rest = MusicStationOption.stations(for: .billboard).filter { $0.decade == nil }
            return (rest.isEmpty ? [] : [.init(title: nil, stations: rest)]) + decades.filter { !$0.stations.isEmpty }
        case .nature:
            return [.init(title: nil, stations: MusicStationOption.stations(for: .nature)),
                    .init(title: "Household Sounds", stations: MusicStationOption.asmrStations)]
        default:
            return [.init(title: nil, stations: MusicStationOption.stations(for: category))]
        }
    }

    static func symbol(for category: StationCategory) -> String {
        switch category {
        case .music: "music.note"
        case .appleRadio: "dot.radiowaves.left.and.right"
        case .billboard: "chart.bar"
        case .nature: "cloud.rain"
        case .focus: "brain.head.profile"
        }
    }
}

/// One category's stations. Picking one plays it with a screensaver behind it.
struct CryoStationList: View {
    struct Shelf: Identifiable {
        let title: String?
        let stations: [MusicStationOption]
        var id: String { title ?? "" }
    }

    let title: String
    let groups: [Shelf]
    @State private var music = AppleMusicPlayback.shared

    var body: some View {
        @Bindable var music = music
        Group {
            #if os(macOS)
            // The Mac shows the song screen in place of the list, as the Apple Music page does.
            if music.fullScreen, music.playingName != nil { AppleMusicScreen() } else { list }
            #else
            list.fullScreenCover(isPresented: $music.fullScreen) { AppleMusicScreen() }
            #endif
        }
        // This list is on top, so it says why a pick didn't play (the Apple Music page underneath can't be seen).
        .onAppear { music.cryoListOpen = true }
        .onDisappear { music.cryoListOpen = false }
        .alert("Apple Music Didn't Play", isPresented: Binding(get: { music.playProblem != nil },
                                                             set: { if !$0 { music.playProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(music.playProblem ?? "")
        }
    }

    private var list: some View {
        Form {
            ForEach(groups) { group in
                Section {
                    ForEach(group.stations, id: \.self) { station in
                        Button { Task { await music.play(station) } } label: {
                            HStack {
                                Label(station.displayName, systemImage: "dot.radiowaves.left.and.right")
                                if music.startingCryo == station {
                                    Spacer()
                                    ProgressView().accessibilityLabel("Starting")
                                }
                            }
                        }
                        .accessibilityIdentifier("cryo-station-\(station.savedKey)")
                    }
                } header: {
                    if let heading = group.title { Text(heading).font(.lyceumHeadline) }
                }
            }
        }
        .formStyle(.grouped)
        .font(.lyceumBody)
        .navigationTitle(title)
    }
}
