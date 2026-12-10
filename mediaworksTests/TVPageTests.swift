//
//  TVPageTests.swift
//  mediaworksTests
//
//  Line 050: the page the Apple TV is on rides in its answer to the phone.
//

import Testing
import Foundation
@testable import mediaworks

struct TVPageTests {
    @Test func thePageArrivesWhole() throws {
        let page = TVPage(tab: "library", route: [.folder("Music Videos"), .folder("Music Videos/Rock"), .playlist("Watchlist"), .recent],
                          highlighted: "Music Videos/Rock/Queensryche - Silent Lucidity.mp4")
        var state = RemoteState(tvName: "Living Room", path: nil, isPlaying: false)
        state.page = page
        let back = try JSONDecoder().decode(RemoteState.self, from: JSONEncoder().encode(state))
        #expect(back.page == page)
    }

    @Test func anOlderAppleTVStillAnswers() throws {
        let old = Data(#"{"tvName":"Living Room","isPlaying":true,"path":"Movies/m.mp4"}"#.utf8)
        let state = try JSONDecoder().decode(RemoteState.self, from: old)
        #expect(state.page == nil)
        #expect(state.isPlaying)
    }
}
