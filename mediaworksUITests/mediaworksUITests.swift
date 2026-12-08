//
//  mediaworksUITests.swift
//  mediaworksUITests
//
//  Created by Michael Fluharty on 10/6/26.
//

import XCTest

final class mediaworksUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation
    }

    // REM  HIS REPORT, 2026-10-15 09:01 on his iPhone, build 192: "none of the playlists or folders expand when tapped".
    // REM  Needs a Mac serving the library on the network (HomeLAB B). A folder row must open its folder.
    @MainActor
    func testPhoneFolderOpensWhenTapped() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-librarySource", "mac"]   // past the 004.1 setup question
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Music Videos'")).firstMatch
        guard row.waitForExistence(timeout: 90) else {
            XCTFail("No library on screen — the simulator never heard a Mac (not the tap bug)")
            return
        }
        snap("1 Library", app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Music Videos"].waitForExistence(timeout: 5),
                      "Tapping the Music Videos folder did not open it")
        snap("2 Music Videos open", app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5) && row.isHittable, "Back did not return to the Library")
        // The sideways swipe still goes to the Theater page, and back.
        // Only the Theater page shows "Theater" (or, with an Apple TV on the network, its "Apple TV" remote) —
        // a row merely sliding under the swipe cannot fake it. (The first two versions of this check could.)
        let theater = app.staticTexts.matching(NSPredicate(format: "label == 'Theater' OR label == 'Apple TV'")).firstMatch
        XCTAssertFalse(theater.exists, "The Theater page was already showing")
        app.swipeLeft()
        XCTAssertTrue(theater.waitForExistence(timeout: 3), "Swiping left did not go to the Theater page")
        snap("3 Theater", app)
        app.swipeRight()
        XCTAssertTrue(theater.waitForNonExistence(timeout: 3) && row.waitForExistence(timeout: 3),
                      "Swiping right did not come back to the Library page")
    }

    // REM  CHECK FOR NEW VIDEOS (052), 2026-12-08: the button, the result in words, and the spinner while it runs. Only on the
    // REM  made-up library "Test Mac", whose last check brought 3 videos: on a real one, the button would really ask.
    #if os(iOS)
    @MainActor
    func testCheckForNewVideosSaysWhatCameIn() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.staticTexts["From Test Mac"].waitForExistence(timeout: 30), "Needs the made-up library")
        let check = app.buttons["refreshSubscriptions"]
        app.buttons["streamLibrary"].tap()
        app.buttons["subscriptions"].tap()
        XCTAssertTrue(check.waitForExistence(timeout: 5), "No Check for New Videos on the Subscriptions page")
        XCTAssertEqual(check.label, "Check for New Videos")
        XCTAssertTrue(app.staticTexts["checkResult"].label.hasPrefix("3 new videos"), "The result is not in plain words")
        snap("1 Result", app)
        check.tap()
        let busy = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Checking for new videos'")).firstMatch
        XCTAssertTrue(busy.waitForExistence(timeout: 5), "Nothing shows while it checks")
        snap("2 Checking", app)
    }
    #endif

    // REM  HIS TESTFLIGHT FEEDBACK, 2026-12-08, build 312 on the iPhone 16e: "What if i dont want to sync to my phone and only
    // REM  want to stream to it?" and "Where is delete?". Needs a library in the cache with the folder New Videos › Channel
    // REM  (a made-up one: this test trashes a file, so it never runs against a real Mac). Skipped without it.
    #if os(iOS)
    @MainActor
    func testPhoneStreamsWithoutSyncAndDeletes() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-librarySource", "mac", "-deviceInstantDelete", "NO"]
        app.launch()
        let stream = app.buttons["streamLibrary"]
        XCTAssertTrue(stream.waitForExistence(timeout: 30), "Lyceum Media has no way to stream")
        try XCTSkipUnless(app.staticTexts["From Test Mac"].exists, "Only runs on the made-up library")
        snap("1 Media", app)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Sync is Off"].waitForExistence(timeout: 3), "The sync line still asks for syncing")
        snap("2 Media foot", app)
        app.swipeDown()
        stream.tap()
        XCTAssertTrue(app.navigationBars["Lyceum Library"].waitForExistence(timeout: 5), "Stream did not open Lyceum Library")
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPad has its own Move to Trash row")
        for folder in ["New Videos", "Channel"] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", folder)).firstMatch.tap()
            XCTAssertTrue(app.navigationBars[folder].waitForExistence(timeout: 5))
        }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'A Short One'")).firstMatch
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["Play from Your Mac"].waitForExistence(timeout: 5), "No streaming Play with sync off")
        let trash = app.buttons["moveToTrash"]
        for _ in 0..<4 where !trash.isHittable { app.swipeUp() }
        XCTAssertTrue(trash.isHittable, "No Move to Trash on the iPhone's file page")
        snap("3 File page", app)
        trash.tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 3), "Move to Trash did not ask first")
        snap("4 Asks first", app)
        ask.buttons["Cancel"].tap()
        XCTAssertTrue(trash.waitForExistence(timeout: 3), "Cancel left the file page")
        trash.tap()
        ask.buttons["Move to Trash"].tap()
        XCTAssertTrue(app.navigationBars["Channel"].waitForExistence(timeout: 5), "The page stayed on a file that is gone")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The trashed file is still listed")
        snap("5 Gone", app)
    }
    #endif

    // REM  AMBER 001.13 / 002.2, coded 2026-11-07 at his "yes start 001.13": Settings has a Local Network section with a
    // REM  status line and an Access Local Network button, reachable with no eyes (identifiers) and passing Apple's audit.
    // REM  ⚠️ The Simulator never asks for Local Network (only real devices enforce it), so the "off" path can't be shown
    // REM  here — this checks the section, the button, and that nothing on the Settings sheet fails the audit.
    @MainActor
    func testLocalNetworkSettingsSection() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments += ["-librarySource", "mac"]   // past the 004.1 setup question
        app.launch()
        // REM  FIXED 2026-11-07 (his Xcode run on iPhone Duo): tapping buttons["Settings"].firstMatch hit the 12-point
        // REM  "Settings" page dot at the top and the screen stayed on Media. On iPhone, Settings is page 4 of the
        // REM  sideways pager (PhonePlayer.swift) — swipe to it the way he does, and wait for its title.
        let settingsTitle = app.navigationBars["Settings"]
        var pages = 0
        // REM  2026-11-07 run 2: app.swipeLeft() (mid-window) moved Media→Library→Theater, then nothing on Theater. A
        // REM  thumb swipe across the upper third (where the Theater's content sits) tells "swipe dead" from "target small".
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3))
        while !settingsTitle.exists && pages < 4 { from.press(forDuration: 0.05, thenDragTo: to); pages += 1; _ = settingsTitle.waitForExistence(timeout: 2) }
        XCTAssertTrue(settingsTitle.exists, "Swiping left never reached the Settings page")
        let button = app.buttons["accessLocalNetwork"]
        var swipes = 0
        while !(button.exists && button.isHittable) && swipes < 8 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(button.exists && button.isHittable, "No Access Local Network button in Settings")
        let status = app.staticTexts.matching(identifier: "localNetworkStatus").firstMatch
        XCTAssertTrue(status.exists, "No Local Network status line in Settings")
        print("LOCALNET status: \(status.label)")
        snap("Settings — Local Network", app)
        do {
            try app.performAccessibilityAudit(for: [.contrast, .elementDetection, .hitRegion, .sufficientElementDescription]) { issue in
                print("AUDIT [Settings] \(issue.auditType) — \(issue.compactDescription) — \(issue.element?.label ?? "?")")
                return false
            }
        } catch {
            XCTFail("Accessibility audit failed on Settings: \(error)")
        }
    }

    #if os(iOS)
    // REM  AMBER 004.1 — his word 2026-11-06 + his ruling 2026-11-09 "videos i put on my self should play and be copied to the
    // REM  lyceum" (MyVideos.swift). The setup question shows; Only This iPhone opens the device screen with Your Videos and
    // REM  both Add buttons; its Settings has Where Mediaworks Looks and NOT the Your Mac section; Apple's audit on each screen.
    @MainActor
    func testLibrarySourceSetupAndYourVideos() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments += ["-resetLibrarySource", "YES"]   // as on a first launch (clears the choice, never pins it)
        app.launch()
        let onlyHere = app.buttons["onlyThisDevice"]
        XCTAssertTrue(onlyHere.waitForExistence(timeout: 10), "No setup question at first launch")
        XCTAssertTrue(app.buttons["findYourMac"].exists, "No Find Your Mac choice")
        XCTAssertTrue(app.buttons["setUpLater"].exists, "No Set Up Later — setup must never be mandatory (his 251 rule)")
        snap("004.1 setup", app)
        audit("Setup", app)
        onlyHere.tap()
        XCTAssertTrue(app.buttons["addFromPhotos"].waitForExistence(timeout: 5), "No Add From Photos on the device screen")
        XCTAssertTrue(app.buttons["addFromFiles"].exists, "No Add From Files on the device screen")
        XCTAssertTrue(app.staticTexts["Synced From Your Mac"].exists, "No Synced From Your Mac section")
        snap("004.1 only this device", app)
        audit("On This Device", app)
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings did not open")
        XCTAssertTrue(app.staticTexts["Where Mediaworks Looks"].exists, "No Where Mediaworks Looks section")
        XCTAssertFalse(app.staticTexts["Which Mac"].exists, "Which Mac shows in Only This Device — it would start the network search")
        snap("004.1 settings", app)
        audit("Settings (device only)", app)
    }

    private func audit(_ screen: String, _ app: XCUIApplication) {
        do {
            try app.performAccessibilityAudit(for: [.contrast, .elementDetection, .hitRegion, .sufficientElementDescription]) { issue in
                print("AUDIT [\(screen)] \(issue.auditType) — \(issue.compactDescription) — \(issue.element?.label ?? "?")")
                return false
            }
        } catch {
            XCTFail("Accessibility audit failed on \(screen): \(error)")
        }
    }
    #endif

    #if os(macOS)
    // REM  HIS ASK 2026-11-08: the Mac's waiting-for-caller (Status) page shows the build really big, whether it was
    // REM  updated, and the system/network status (StandbyBoard.swift). Reached by keyboard-free click on the Status
    // REM  mode button; every line found by identifier; Apple's audit on the page.
    @MainActor
    func testMacStandbyBoardShowsBuild() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launch()
        let status = app.buttons["Status"].firstMatch
        if status.waitForExistence(timeout: 10) { status.click() }
        let number = app.staticTexts["standbyBuildNumber"]
        XCTAssertTrue(number.waitForExistence(timeout: 10), "No build number on the Status page")
        print("STANDBY build label: \(number.label)")
        // REM  Big-window lines; standbyDisk is left out on purpose — it only shows when the Lyceum is on another drive.
        for id in ["standbyUpdateLine", "standbyRestartLine", "standbyHealth", "standbyMac", "standbyMacOS", "standbyNetwork",
                   "standbyServing", "standbyStreams", "standbyLastConnection", "standbyLyceum", "standbyMacUptime", "standbyAppUptime"] {
            let e = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(e.exists, "Missing \(id) on the Status page")
            print("STANDBY \(id): \(e.label)")
        }
        snap("Mac Status — standby board", app)
        do {
            try app.performAccessibilityAudit(for: [.contrast, .elementDetection, .sufficientElementDescription]) { issue in
                print("AUDIT [Mac Status] \(issue.auditType) — \(issue.compactDescription) — \(issue.element?.label ?? "?")")
                return false
            }
        } catch {
            XCTFail("Accessibility audit failed on the Mac Status page: \(error)")
        }
    }
    #endif

    private func snap(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
