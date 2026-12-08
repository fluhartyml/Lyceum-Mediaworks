//
//  PlayOnTests.swift
//  mediaworksTests
//

import Testing
import Foundation
@testable import mediaworks

@MainActor
struct PlayOnTests {
    private func defaults() -> UserDefaults {
        let name = "PlayOnTests." + UUID().uuidString
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }
    private func command(_ action: RemoteCommand.Action, _ device: String?) -> RemoteCommand {
        var c = RemoteCommand(action: action)
        c.device = device
        c.deviceName = "iPhone"
        return c
    }

    @Test func aNewDeviceWaitsForAYesAndIsRemembered() {
        let d = defaults(), access = RemoteAccess(defaults: d)
        var ran = 0
        access.request(command(.play, "a")) { ran += 1 }
        #expect(ran == 0 && access.state("a") == .asking)
        access.answer(true)
        #expect(ran == 1 && access.state("a") == .allowed)
        access.request(command(.next, "a")) { ran += 1 }
        #expect(ran == 2 && RemoteAccess(defaults: d).state("a") == .allowed)
        access.remove("a")
        #expect(RemoteAccess(defaults: d).state("a") == .refused)
    }

    @Test func aNoHoldsUntilTheTVIsPickedAgain() {
        let access = RemoteAccess(defaults: defaults())
        var ran = false
        access.request(command(.play, "a")) { ran = true }
        access.answer(false)
        access.request(command(.play, "a")) { ran = true }
        #expect(!ran && access.asking == nil && access.state("a") == .refused)
        access.request(command(.connect, "a")) {}
        #expect(access.asking?.id == "a")
    }

    @Test func aDeviceWithNoIDIsNeverAllowed() {
        let access = RemoteAccess(defaults: defaults())
        var ran = false
        access.request(command(.play, nil)) { ran = true }
        #expect(!ran && access.asking == nil && access.state(nil) == .refused)
    }

    #if !os(tvOS)
    @Test func aSilentTVHandsBackToThisDeviceAndThePickIsKept() {
        let d = defaults(), remote = TVRemote(defaults: d), tv = RemoteTV(id: "1", name: "Den")
        remote.pick(tv)
        remote.checkReach(now: .now + TVRemote.patience - 2)
        #expect(remote.picked == tv && remote.missing == nil)
        remote.checkReach(now: .now + TVRemote.patience + 2)
        #expect(remote.picked == nil && remote.missing == "Den")
        #expect(TVRemote(defaults: d).picked == tv)
        remote.pick(nil)
        #expect(TVRemote(defaults: d).picked == nil && remote.missing == nil)
    }

    @Test func thePickFollowsTheTVNotItsName() {
        let remote = TVRemote(defaults: defaults())
        remote.pick(RemoteTV(id: "1", name: "Apple TV"))
        remote.found([RemoteTV(id: "2", name: "Apple TV"), RemoteTV(id: "1", name: "Apple TV (2)")])
        #expect(remote.picked?.id == "1" && remote.target == "Apple TV (2)")
    }
    #endif

    /// An Apple TV on an older build answers without the new fields.
    @Test func anOlderTVStillDecodes() throws {
        let old = try JSONDecoder().decode(RemoteState.self, from: Data(#"{"tvName":"Den","isPlaying":false}"#.utf8))
        #expect(old.access == nil && old.path == nil)
    }
}
