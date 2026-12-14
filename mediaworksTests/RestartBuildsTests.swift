//
//  RestartBuildsTests.swift
//  mediaworksTests
//
//  Line 048: both builds under Restart Server, and what the row says once the server is back.
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct RestartBuildsTests {
    @Test func bothBuildsShowUnderTheButton() {
        #expect(RestartServerRow.between == "\n")
        #expect(RestartServerRow.builds(here: "This iPhone", mine: 352, mac: "HomeLAB B", server: 350, isThisMac: false)
                == "This iPhone: Build 352\(RestartServerRow.between)HomeLAB B: Build 350")
        #expect(RestartServerRow.builds(here: "This Mac", mine: 356, mac: "HomeLAB B", server: nil, isThisMac: true) == "This Mac: Build 356")
        #expect(RestartServerRow.builds(here: "This iPad", mine: 356, mac: "HomeLAB B", server: nil, isThisMac: false)
                == "This iPad: Build 356\(RestartServerRow.between)HomeLAB B: build not known")
    }

    @Test func theRowSaysWhetherTheUpdateTook() {
        #expect(RestartServerRow.outcome(mac: "HomeLAB B", before: 350, after: 352, mine: 352) == "HomeLAB B updated to 352.")
        #expect(RestartServerRow.outcome(mac: "HomeLAB B", before: 350, after: 350, mine: 352)
                == "HomeLAB B is still on 350. Restart again once TestFlight has the update.")
        #expect(RestartServerRow.outcome(mac: "HomeLAB B", before: 352, after: 352, mine: 352) == "HomeLAB B is back, on build 352.")
    }

    @Test func theWatchWaitsForTheServerToGoQuietThenComeBack() async {
        // Old copy answers, then silence, then the same build: "still on".
        var answers: [Int?] = [350, nil, nil, 350]
        let text = await RestartServerRow.watch(mac: "HomeLAB B", before: 350, mine: 352, minutes: 1) { answers.isEmpty ? 350 : answers.removeFirst() }
        #expect(text == "HomeLAB B is still on 350. Restart again once TestFlight has the update.")
    }

    @Test func onlyTheBuildIsReadFromTheAnswer() {
        let data = Data(#"{"macName":"HomeLAB B","serverBuild":"352 · fa87e70","root":{}}"#.utf8)
        #expect(ServerBuildOnly.number(in: data) == 352)
        #expect(ServerBuildOnly.number(in: Data(#"{"macName":"Old"}"#.utf8)) == nil)
    }
}
