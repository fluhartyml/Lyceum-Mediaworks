//
//  TVPage.swift
//  mediaworks
//
//  Line 050: your phone shows the page your Apple TV is on.
//
// REM  HIS WORDS, 2026-12-10 09:10–09:13: "for the ios apple tv companion app can the screen on the ios device be in synch with the
// REM  apple tv?" · "when i say live mirror i am talking about static pages and not flowing live video mirroring" · "it wont be using
// REM  custom code will it?" → "sounds good". Locked as written: when the TV changes page, it tells the phone which page, folder
// REM  and highlighted item it is on; the phone draws that page in its own iPhone layout, with no video.
// REM  · THE SMALL MESSAGE IS OURS, the rest is Apple's: it rides in the answer the phone already gets every 2 seconds
// REM    (RemoteState.page, TVRemote.keepWatching), over the same Network framework connection. No new pairing (line 011).
// REM  · PAGES HAVE NAMES (LibraryRoute), so the same page can be opened on either device: Apple's NavigationStack(path:).
// REM  · THE PHONE FOLLOWS ONLY WHEN THE TV MOVES, and only while Play On is that TV, so it never fights a page you opened yourself
// REM    until the TV changes page again.
//

import Foundation
import Observation

/// A page below the top of the library, by name — the same on every device.
nonisolated enum LibraryRoute: Hashable, Codable, Sendable {
    case folder(String)
    case playlist(String)
    case recent
}

/// The pages open in one library tab, top first.
@MainActor
@Observable
final class LibraryNavigation {
    var route: [LibraryRoute] = []
}

/// What the Apple TV is showing: its tab, the library pages open in it, and the row the remote is on.
nonisolated struct TVPage: Codable, Sendable, Equatable {
    /// An AppModule's raw value, or "settings".
    var tab: String
    var route: [LibraryRoute]
    /// The library path of the highlighted file or folder.
    var highlighted: String?
}

#if os(tvOS)
/// The page this Apple TV is on now, kept by TVHome and the library pages, read when a phone asks.
@MainActor
final class TVPageNow {
    static let shared = TVPageNow()
    var tab = ""
    var route: [LibraryRoute] = []
    var highlighted: String?
    var page: TVPage { TVPage(tab: tab, route: route, highlighted: highlighted) }
}
#endif
