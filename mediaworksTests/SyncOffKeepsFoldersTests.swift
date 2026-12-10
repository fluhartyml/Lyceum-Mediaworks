//
//  SyncOffKeepsFoldersTests.swift
//  mediaworksTests
//
//  Line 053: a folder's sync switch shows what really comes to this device, and turning sync off and on keeps your folders.
//

#if !os(macOS)
import Testing
import Foundation
@testable import mediaworks

@MainActor
struct SyncOffKeepsFoldersTests {
    /// A clean device for each test, put back as it was afterwards.
    private func withCleanSync(_ body: (DeviceSync) -> Void) {
        let sync = DeviceSync()
        let mode = sync.mode, choices = sync.folderChoices, parked = sync.parkedFolders
        defer { sync.mode = mode; sync.folderChoices = choices; sync.parkedFolders = parked }
        sync.mode = .off
        sync.folderChoices = [:]
        sync.parkedFolders = nil
        body(sync)
    }

    @Test func theFirstTimeOnEveryFolderComesOn() {
        withCleanSync { sync in
            sync.syncsCheckedOnly = true
            #expect(sync.mode == .manual)
            #expect(sync.isSyncing("Music Videos"))
            #expect(sync.isSyncing("Home Videos/Birthdays"))
        }
    }

    @Test func offTurnsEveryFolderOffAndOnBringsBackJustThose() {
        withCleanSync { sync in
            sync.syncsCheckedOnly = true
            sync.folderChoices = ["Music Videos": true]
            sync.syncsCheckedOnly = false
            #expect(!sync.isSyncing("Music Videos"))
            #expect(sync.folderChoices.isEmpty)
            sync.syncsCheckedOnly = true
            #expect(sync.isSyncing("Music Videos"))
            #expect(!sync.isSyncing("Movies"))
            // Kept across launches.
            #expect(DeviceSync().parkedFolders == ["Music Videos": true])
        }
    }

    @Test func oneFolderOnTurnsSyncBackOnForThatFolderAlone() {
        withCleanSync { sync in
            sync.folderChoices = ["Movies": true]          // an old pick from before line 053, shown off while sync is off
            #expect(!sync.isSyncing("Movies"))
            sync.switchFolder("Music Videos", on: true)
            #expect(sync.mode == .manual)
            #expect(sync.isSyncing("Music Videos"))
            #expect(!sync.isSyncing("Movies"))
        }
    }

    @Test func switchingBetweenTheTwoKeepsTheFolders() {
        withCleanSync { sync in
            sync.syncsCheckedOnly = true
            sync.folderChoices = ["Music Videos": true]
            sync.syncsEverything = true
            #expect(sync.mode == .automatic)
            #expect(sync.folderChoices["Music Videos"] == true)
        }
    }
}
#endif
