//
//  TVPageTitle.swift
//  mediaworks
//
//  A page's name. On Apple TV the title bar is hidden and the name is the first line of the list instead.
//
// REM  NO TITLE BAND ON THE APPLE TV — his word 2026-12-09, from his Apple TV shakedown: "the fade is not translucent it is
// REM  opaque so it cuts off the top two or three files folders play buttons maybe four lines get hidden behind solid black" ·
// REM  "all of them, the folder file lists mostly i am not a fan of that effect ... do the same to the top one". In the simulator
// REM  the band was the page title: about 300 points of solid strip at the top that rows slid under. The top Library page already
// REM  hid its title (538ed82) and lost no rows, so every page does the same now. The name still reads as the page's heading,
// REM  inside the list, and scrolls away with it.
//

import SwiftUI

extension View {
    /// The page's title. On Apple TV the bar is hidden; put `TVListHeading` first in the list so the name still shows.
    @ViewBuilder func pageTitle(_ title: String) -> some View {
        #if os(tvOS)
        navigationTitle(title).toolbarVisibility(.hidden, for: .navigationBar)
        #else
        navigationTitle(title)
        #endif
    }
}

/// Apple TV: the page's name as the first line of its list. Elsewhere the title bar shows it, so nothing.
struct TVListHeading: View {
    let title: String

    var body: some View {
        #if os(tvOS)
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
            .listRowBackground(Color.clear)
        #endif
    }
}
