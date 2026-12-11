//
//  mediaworksUITests.swift
//  mediaworksUITests
//
//  Created by Michael Fluharty on 10/6/26.
//

import XCTest
import Vision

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
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation
    }

    #if !os(tvOS)
    // REM  HIS REPORT, 2026-10-15 09:01 on his iPhone, build 192: "none of the playlists or folders expand when tapped".
    // REM  Needs a Mac serving the library on the network (HomeLAB B). A folder row must open its folder.
    @MainActor
    func testPhoneFolderOpensWhenTapped() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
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
    }
    #endif

    // REM  MODULES — amber 2026-12-08 line 003 (Modules.swift): Apple's tab bar, and Settings → Modules turns one off, moves one,
    // REM  and both are kept after a relaunch. Only on the made-up library "Test Mac". iPhone only: the iPad uses Apple's own Edit.
    #if os(iOS)
    @MainActor
    func testModulesTurnOffMoveAndAreKept() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.staticTexts["From Test Mac"].waitForExistence(timeout: 30), "Needs the made-up library")
        snap("1 Tabs", app)
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPad uses Apple's own tab customization")
        let tabs = app.tabBars.firstMatch
        let names = ["Media", "Library", "Subscriptions", "Theater", "Apple Music"]
        for name in names { XCTAssertTrue(tabs.buttons[name].exists, "No \(name) tab") }
        XCTAssertFalse(tabs.buttons["More"].exists, "iOS added a More tab")
        for name in names {
            tabs.buttons[name].tap()
            XCTAssertTrue(app.buttons["settingsGear"].waitForExistence(timeout: 5), "No Settings gear on \(name)")
            snap("2 \(name)", app)
        }
        app.buttons["settingsGear"].firstMatch.tap()
        app.buttons["modules"].firstMatch.tap()
        let theater = app.switches["module-theater"]
        XCTAssertTrue(theater.waitForExistence(timeout: 5), "No switch for Theater")
        audit("Modules", app)
        theater.switches.firstMatch.tap()
        app.switches["module-subscriptions"].press(forDuration: 1.2)
        app.buttons["Move Up"].tap()
        snap("3 Modules", app)
        app.terminate()
        app.launch()
        XCTAssertTrue(tabs.waitForExistence(timeout: 30))
        XCTAssertFalse(tabs.buttons["Theater"].exists, "Theater came back after a relaunch")
        XCTAssertLessThan(tabs.buttons["Subscriptions"].frame.minX, tabs.buttons["Library"].frame.minX, "The new order was not kept")
        snap("4 After relaunch", app)
    }
    #endif

    // REM  A DAY'S ORDER (line 006): oldest first at the start, the sort menu turns it round, and the choice is kept.
    #if os(iOS)
    @MainActor
    func testADayIsOldestFirstAndCanBeTurnedRound() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]
        app.launch()
        func open() {
            XCTAssertTrue(app.buttons["Subscriptions"].firstMatch.waitForExistence(timeout: 30))
            app.buttons["Subscriptions"].firstMatch.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Monday, December 7'")).firstMatch.tap()
        }
        func top(_ name: String) -> CGFloat { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).allElementsBoundByIndex.map(\.frame.minY).filter { $0 > 0 }.max() ?? 0 }
        open()
        XCTAssertTrue(app.buttons["daySort"].firstMatch.waitForExistence(timeout: 5), "No sort menu")
        snap("1 Oldest first", app)
        XCTAssertLessThan(top("First"), top("Second"), "A day does not start oldest first")
        app.buttons["daySort"].firstMatch.tap()
        app.buttons["Newest First"].firstMatch.tap()
        sleep(1)
        snap("2 Newest first", app)
        app.terminate()
        app.launch()
        open()
        XCTAssertTrue(app.buttons["daySort"].firstMatch.waitForExistence(timeout: 5))
        snap("3 After relaunch", app)
        XCTAssertLessThan(top("Second"), top("First"), "The order was not kept")
    }
    #endif

    // REM  WATCHED MARKS (line 007, WatchMarks.swift): a new day shows its count; Mark All clears it there and on the tab.
    #if os(iOS)
    @MainActor
    func testUnwatchedCountsClearWhenMarked() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.buttons["Subscriptions"].firstMatch.waitForExistence(timeout: 30))
        app.buttons["Subscriptions"].firstMatch.tap()
        let monday = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Monday, December 7'")).firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        snap("1 Counts", app)
        XCTAssertTrue(monday.label.contains("2 unwatched"), "The day has no count: \(monday.label)")
        monday.tap()
        XCTAssertTrue(app.staticTexts["New"].firstMatch.waitForExistence(timeout: 5), "No New mark")
        snap("2 New", app)
        audit("A day", app)
        app.buttons["markAll"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Watched"].firstMatch.waitForExistence(timeout: 5), "Nothing was marked")
        snap("3 Watched", app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        XCTAssertFalse(monday.label.contains("unwatched"), "The count did not clear")
        snap("4 Cleared", app)
    }
    #endif

    // REM  YOUR OWN ORDER FOR A FOLDER (line 012, FolderOrder.swift): press and hold moves a file, Edit is there, Sort by Name goes back.
    #if os(iOS)
    @MainActor
    func testAFolderKeepsYourOrder() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        func row(_ name: String) -> XCUIElement { app.staticTexts[name].firstMatch }
        XCTAssertTrue(app.buttons["Library"].firstMatch.waitForExistence(timeout: 30))
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(row("New Videos").waitForExistence(timeout: 5))
        row("New Videos").tap()
        XCTAssertTrue(row("Channel").waitForExistence(timeout: 5))
        audit("A folder", app)   // here, where no row runs under Apple's glass tab bar, which fails its contrast check
        row("Channel").tap()
        let boats = row("Boats at Sunrise"), short = row("A Short One")
        XCTAssertTrue(boats.waitForExistence(timeout: 5))
        XCTAssertLessThan(short.frame.minY, boats.frame.minY)
        boats.press(forDuration: 1.2)
        let up = app.buttons["Move Up"].firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 5), "No Move Up")
        snap("1 Menu", app)
        up.tap()
        sleep(1)
        XCTAssertGreaterThan(short.frame.minY, boats.frame.minY, "Move Up did not move it")
        snap("2 Moved", app)
        app.buttons["Edit"].firstMatch.tap()
        sleep(1)
        snap("3 Edit", app)
        app.buttons["Done"].firstMatch.tap()
        app.buttons["sortByName"].firstMatch.tap()
        sleep(1)
        XCTAssertLessThan(short.frame.minY, boats.frame.minY, "Sort by Name did not go back")
        XCTAssertFalse(app.buttons["sortByName"].exists)
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVFolderKeepsYourOrder() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        // Move Up / Move Down are in the Advanced Navigation set since 352 (off by default).
        app.launchArguments += ["-iconBadgeAsked", "YES", "-advancedNavigation", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        func focused(_ name: String) -> Bool {
            app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label CONTAINS %@", name)).firstMatch.exists
        }
        func go(_ name: String) { for _ in 0..<14 where !focused(name) { remote.press(.down); usleep(600_000) }; XCTAssertTrue(focused(name), "Can't reach \(name)") }
        go("New Videos"); remote.press(.select); sleep(2)
        go("Channel"); remote.press(.select); sleep(2)
        go("A Short One")
        if !focused("Boats") { remote.press(.right); sleep(1) }   // from the checkbox to the file, if the focus landed there
        remote.press(.select, forDuration: 1.5); sleep(1)
        snap("1 Menu", app)
        XCTAssertTrue(app.descendants(matching: .any)["Move Down"].firstMatch.exists, "No Move Down")
        for _ in 0..<4 { remote.press(.down); usleep(600_000) }   // Info, Uncheck, Genre…, Watchlists…, Move Down
        remote.press(.select); sleep(2)
        snap("2 Moved", app)
        XCTAssertGreaterThan(app.staticTexts["A Short One"].firstMatch.frame.minY, app.staticTexts["Boats at Sunrise"].firstMatch.frame.minY, "Move Down did not move it")
    }
    #endif

    // REM  THE TOP SHELF (line 014, TopShelfFeed.swift): the home screen, for a look at the shelf above Mediaworks' icon.
    #if os(tvOS)
    @MainActor
    func testTVTopShelfScreens() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        sleep(8)
        remote.press(.home)
        // SHELF_WAIT: time to restart the simulator's home screen (HeadBoard) from the Mac, so it reads the new shelf now and not in minutes.
        sleep(ProcessInfo.processInfo.environment["SHELF_WAIT"].flatMap { UInt32($0) } ?? 3)
        XCUIApplication(bundleIdentifier: "com.apple.HeadBoard").activate()   // the home screen; without it a press reopens Mediaworks
        // Settings is first on the simulator's top row; Mediaworks is a few to the right. Each stop shows that app's shelf.
        for i in 0..<5 {
            sleep(4)
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "\(i + 1) Home"; a.lifetime = .keepAlways; add(a)
            remote.press(.right)
        }
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "It did not come back")
    }
    #endif

    // REM  CONTINUE WATCHING (line 015, ContinueWatching.swift). The run's script leaves two videos and a song stopped partway first.
    #if os(iOS)
    @MainActor
    func testContinueWatchingShowsVideosAndLetsGo() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        let cards = app.buttons.matching(identifier: "continueWatching")
        guard cards.firstMatch.waitForExistence(timeout: 30) else { throw XCTSkip("Needs videos stopped partway") }
        snap("1 Media", app)
        app.buttons["Library"].firstMatch.tap()
        sleep(1)
        snap("2 Library", app)
        func card(_ name: String) -> XCUIElement { cards.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        XCTAssertTrue(card("Boats at Sunrise").exists && card("A Short One").exists)
        XCTAssertFalse(card("Song").exists, "A song is on the row")
        XCTAssertLessThan(card("Boats at Sunrise").frame.minX, card("A Short One").frame.minX, "The last one stopped is not first")
        card("Boats at Sunrise").press(forDuration: 1.2)
        app.buttons["Remove from Continue Watching"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(card("Boats at Sunrise").exists, "It was not removed")
        card("A Short One").tap()
        sleep(3)
        snap("3 Playing", app)
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVContinueWatching() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let cards = app.buttons.matching(identifier: "continueWatching")
        guard cards.firstMatch.waitForExistence(timeout: 30) else { throw XCTSkip("Needs videos stopped partway") }
        sleep(1)
        snap("1 Library", app)
        func on(_ name: String) -> Bool { cards.matching(NSPredicate(format: "hasFocus == true AND label CONTAINS %@", name)).firstMatch.exists }
        for _ in 0..<3 where !on("left") { remote.press(.down); sleep(1) }   // the card under the tab, whichever that is
        if !on("Boats") { remote.press(.left); sleep(1) }
        snap("2 First card", app)
        XCTAssertTrue(on("Boats"), "The row can't be reached")
        remote.press(.right); sleep(1)
        snap("2b Second card", app)
        XCTAssertTrue(on("A Short One"), "Right does not go to the next card")
        remote.press(.down); sleep(1)
        snap("3 Below", app)
        XCTAssertFalse(cards.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists, "Down does not leave the row")
        remote.press(.up); sleep(1)
        remote.press(.select); sleep(4)
        snap("4 Playing", app)
    }
    #endif

    // REM  FOUND IN THE SYSTEM'S SEARCH (line 016, LibrarySearch.swift): pull down on the Home Screen, type a title, pick it, and it plays.
    #if os(iOS)
    @MainActor
    func testATitleIsFoundInSpotlightAndPlays() throws {
        let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.buttons["Library"].firstMatch.waitForExistence(timeout: 30))
        sleep(6)
        XCUIDevice.shared.press(.home)
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        sleep(2)
        let search = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
        let field = [search, home].lazy.map { $0.textFields.firstMatch }.first { $0.waitForExistence(timeout: 5) }
        try XCTUnwrap(field, "No search field").typeText("Boats at Sunrise")
        sleep(5)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "1 Found"; a.lifetime = .keepAlways; add(a)
        let hit = [search, home].lazy.map { $0.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Boats at Sunrise' AND label CONTAINS 'Channel'")).firstMatch }.first { $0.waitForExistence(timeout: 5) }
        try XCTUnwrap(hit, "The title was not found").tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "Mediaworks did not open")
        sleep(3)
        snap("2 Playing", app)
    }
    #endif

    // REM  PLAY ON (line 011): this iPhone test and testTVAllowsAndPlays run at the same time, on two simulators. PLAY_ON names the
    // REM  simulator's Apple TV; without it both are skipped, so a run can never pick a real Apple TV on the network.
    #if os(iOS)
    @MainActor
    func testPlayOnAnAppleTV() throws {
        guard let tv = ProcessInfo.processInfo.environment["PLAY_ON"], !tv.isEmpty else { throw XCTSkip("Needs the Apple TV simulator") }
        func says(_ words: String, _ seconds: TimeInterval) -> Bool {
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: seconds)
        }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        let menu = app.buttons["playOn"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 30), "No Play On")
        menu.tap()
        let choice = app.buttons[tv].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 20), "The Apple TV is not in Play On")
        snap("1 Play On", app)
        choice.tap()
        app.buttons["Theater"].firstMatch.tap()
        XCTAssertTrue(says("Answer the question", 10), "It does not say the TV is asking")
        snap("2 Asking", app)
        let today = app.buttons["Today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 60), "The TV's yes did not arrive")
        snap("3 Allowed", app)
        audit("Remote", app)
        today.tap()
        let third = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Third'")).firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 5), "Today's list is empty")
        snap("4 Today", app)
        third.tap()
        XCTAssertTrue(app.staticTexts["Third"].firstMatch.waitForExistence(timeout: 15), "The remote does not show what the TV plays")
        snap("5 Playing", app)
        app.buttons["Screensaver"].firstMatch.tap()
        XCTAssertTrue(says("No screensaver is showing", 5), "The Screensaver sheet did not open")
        snap("6 Screensaver", app)
        app.buttons["Done"].firstMatch.tap()
        // The Apple TV's test ends and closes the app there: this iPhone takes over and says so.
        XCTAssertTrue(says("can't be reached", 150), "It did not go back to this iPhone")
        snap("7 Back here", app)
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVAllowsAndPlays() throws {
        guard ProcessInfo.processInfo.environment["PLAY_ON"] != nil else { throw XCTSkip("Needs the iPhone simulator") }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let allow = app.buttons["Allow"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 300), "The TV never asked")
        sleep(6)   // long enough for the iPhone to show that it is waiting
        snap("1 Question", app)
        for _ in 0..<3 where !allow.hasFocus { XCUIRemote.shared.press(.up); sleep(1) }
        XCTAssertTrue(allow.hasFocus, "Allow can't be reached with the remote")
        XCUIRemote.shared.press(.select)
        sleep(2)
        XCTAssertFalse(allow.exists, "The question stayed up")
        let playing = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Third'")).firstMatch
        XCTAssertTrue(playing.waitForExistence(timeout: 60), "The pick from the iPhone did not play")
        snap("2 Playing", app)
        sleep(25)
        app.terminate()
    }
    #endif

    // REM  A SUBSCRIPTIONS ROW IS JUST THE VIDEO (lines 028, 029, 030): swipe or press and hold for Move to Folder and Delete, and a full
    // REM  swipe deletes nothing. Check for New Videos is in the top bar on iPhone and iPad.
    #if os(iOS)
    @MainActor
    func testSwipeASubscriptionsVideo() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.buttons["Subscriptions"].firstMatch.waitForExistence(timeout: 30), "No tabs")
        sleep(2)
        app.buttons["Subscriptions"].firstMatch.tap(); sleep(2)
        snap("S1 Subscriptions", app)
        XCTAssertTrue(app.buttons["refreshSubscriptions"].firstMatch.isHittable, "Check for New Videos is not in the top bar")
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Monday' AND elementType IN {9, 48, 75}")).firstMatch.tap(); sleep(2)
        snap("S2 Day", app)
        let video = app.staticTexts["First"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5), "No video")
        XCTAssertFalse(app.buttons["Delete"].exists, "Delete is still on the row")
        // Across the row, not just the word: a short drag counts as a tap.
        func drag(from: CGFloat, to: CGFloat) {
            let width = app.windows.firstMatch.frame.width, y = video.frame.midY, corner = app.coordinate(withNormalizedOffset: .zero)
            corner.withOffset(CGVector(dx: width * from, dy: y)).press(forDuration: 0.05, thenDragTo: corner.withOffset(CGVector(dx: width * to, dy: y)))
            sleep(1)
        }
        drag(from: 0.8, to: 0.45)
        snap("S3 Swiped", app)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.isHittable && app.buttons["Move to Folder"].firstMatch.isHittable, "The two swipe actions are not there")
        app.staticTexts["Second"].firstMatch.tap(); sleep(1)       // closes it, opens nothing
        // All the way across.
        drag(from: 0.95, to: 0.02)
        snap("S4b Full swipe", app)
        XCTAssertTrue(video.exists && !app.alerts.firstMatch.exists, "A full swipe acted by itself")
        if app.buttons["Delete"].exists { app.staticTexts["Second"].firstMatch.tap(); sleep(1) }       // closes it, opens nothing
        video.press(forDuration: 1.2); sleep(1)
        snap("S5 Press and hold", app)
        XCTAssertTrue(app.buttons["Delete"].exists && app.buttons["Move to Folder…"].exists, "Press and hold lacks them")
        // One ask, not two (his word 2026-12-09): choosing Delete is the answer.
        app.buttons["Delete"].firstMatch.tap(); sleep(1)
        snap("S6 Deleted", app)
        XCTAssertFalse(app.alerts.firstMatch.exists, "Delete asked a second time")
        XCTAssertTrue(video.waitForNonExistence(timeout: 5), "Delete did not take the video away")
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVSubscriptionsRowIsJustTheVideo() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }
        remote.press(.select); sleep(2)
        let video = app.buttons["First"].firstMatch
        for _ in 0..<6 where !video.hasFocus { remote.press(.down); sleep(1) }
        snap("S1 On the video", app)
        XCTAssertTrue(video.hasFocus, "The video can't be reached")
        XCTAssertFalse(app.buttons["Delete"].exists || app.buttons["Move to Folder"].exists, "The icon buttons are still there")
        remote.press(.select, forDuration: 1.5); sleep(2)
        snap("S2 Press and hold", app)
        let menu = app.descendants(matching: .any)
        XCTAssertTrue(menu["Move to Folder…"].firstMatch.exists && menu["Move to Trash"].firstMatch.exists, "Press and hold lacks them")
    }
    #endif

    // REM  RESTART SERVER (line 044): one press asks the Mac and says what happens; a Mac that does not answer is said so.
    #if os(iOS)
    @MainActor
    func testRestartServer() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs the Test Mac") }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        let gear = app.buttons["settingsGear"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 30), "No Settings gear")
        sleep(5)
        gear.tap()
        let button = app.buttons["restartServer"].firstMatch
        for _ in 0..<12 where !(button.exists && button.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(button.exists && button.isHittable, "No Restart Server in Settings")
        app.swipeUp(velocity: 200)
        snap("F1 Before", app)
        XCTAssertTrue(button.isEnabled, "Restart Server is off")
        button.tap()
        let result = app.staticTexts["restartResult"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label CONTAINS 'is restarting'"), evaluatedWith: result)
        waitForExpectations(timeout: 15)
        XCTAssertFalse(app.alerts.firstMatch.exists, "It asked: a press is the yes")
        snap("F2 Restarting", app)
        button.tap()
        expectation(for: NSPredicate(format: "label CONTAINS 'can’t be reached'"), evaluatedWith: result)
        waitForExpectations(timeout: 40)
        snap("F3 Not reached", app)
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVRestartServer() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs the Test Mac") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        sleep(5)
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<3 { remote.press(.right); sleep(2) }      // Subscriptions, Apple Music, Settings
        snap("F0 Settings", app)
        let button = app.buttons["restartServer"].firstMatch
        // On the TV the row has the focus, not the button in it.
        let row = app.cells.containing(NSPredicate(format: "identifier == 'restartServer'")).firstMatch
        func reached() -> Bool { (button.exists && button.hasFocus) || (row.exists && row.hasFocus) }
        for _ in 0..<60 where !reached() { remote.press(.down); usleep(600_000) }
        XCTAssertTrue(reached(), "Restart Server can't be reached with the remote")
        snap("F1 Before", app)
        remote.press(.select)
        let result = app.staticTexts["restartResult"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label CONTAINS 'is restarting'"), evaluatedWith: result)
        waitForExpectations(timeout: 15)
        sleep(1)
        snap("F2 Restarting", app)
    }
    #endif

    // REM  LINE 048: both builds under Restart Server. Read only — the button is never pressed here.
    #if os(tvOS)
    @MainActor
    func testTVRestartShowsBothBuilds() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        sleep(5)
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 { remote.press(.right); sleep(2) }
        // Restart Server is on the Advanced page (352). Select is pressed only once Advanced itself has the focus, so a stray
        // press can never pick another Mac on the way down.
        let advanced = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label CONTAINS 'Advanced'")).firstMatch
        for _ in 0..<150 where !advanced.exists { remote.press(.down); usleep(500_000) }
        XCTAssertTrue(advanced.exists, "Advanced can't be reached with the remote")
        guard advanced.exists else { return }
        remote.press(.select); sleep(2)
        let builds = app.staticTexts["restartBuilds"].firstMatch
        for _ in 0..<60 where !builds.exists { remote.press(.down); usleep(500_000) }
        XCTAssertTrue(builds.exists, "No build line under Restart Server")
        for _ in 0..<3 { remote.press(.down); usleep(500_000) }   // bring the line itself up on screen
        snap("048 Both builds", app)
        XCTAssertTrue(builds.label.hasPrefix("This Apple TV: Build "), "Reads: \(builds.label)")
        XCTAssertTrue(builds.label.contains("\nTest Mac: Build 327"), "Reads: \(builds.label)")
    }
    #endif

    // REM  NO FADED ROWS, his 2026-12-08: "you dont see the top rows or the botttom rows because the frosted band goes from cler
    // REM  to black". Pictures of a long list in the middle and at its end, on the top page. Needs a library with 30 folders.
    #if os(tvOS)
    @MainActor
    func testTVLongListEdges() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs the Test Mac") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "No tab bar")
        sleep(5)
        snap("F0 Start", app)
        for _ in 0..<16 { remote.press(.down); usleep(400_000) }
        sleep(2); snap("F1 Middle going down", app)
        for _ in 0..<5 { remote.press(.up); usleep(400_000) }
        sleep(2); snap("F2 Middle going up", app)
        for _ in 0..<30 { remote.press(.down); usleep(300_000) }
        sleep(2); snap("F3 End", app)
        XCTAssertTrue(app.staticTexts["From Test Mac"].firstMatch.exists, "The build text is not at the end")
    }
    #endif

    // REM  A DELETE OR MOVE THAT FAILS (line 031), against a Test Mac that refuses "First", never answers about "Second", takes the
    // REM  move of "First" and fails it afterwards, and deletes "Third". The first two come back with Apple's alert; Third just goes.
    #if os(iOS)
    @MainActor
    func testAFailedDeleteComesBackAndSaysWhy() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that refuses") }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.buttons["Subscriptions"].firstMatch.waitForExistence(timeout: 30), "No tabs")
        sleep(3)
        app.buttons["Subscriptions"].firstMatch.tap(); sleep(2)
        func open(_ day: String) {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType IN {9, 48, 75}", day)).firstMatch.tap(); sleep(2)
        }
        func hold(_ title: String, _ choice: String) {
            app.staticTexts[title].firstMatch.press(forDuration: 1.2); sleep(1)
            app.buttons[choice].firstMatch.tap()
        }
        func says(_ title: String, _ words: String, _ picture: String) {
            XCTAssertTrue(app.alerts[title].waitForExistence(timeout: 40), "No alert: \(title)")
            snap(picture, app)
            XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists, "The alert does not say why")
            app.alerts.buttons["OK"].tap(); sleep(1)
        }
        open("Monday")
        hold("First", "Delete")
        says("“First” Wasn’t Deleted", "permission", "F1 Refused")
        XCTAssertTrue(app.staticTexts["First"].firstMatch.exists, "First did not come back")
        hold("Second", "Delete")
        says("“Second” Wasn’t Deleted", "can’t be reached", "F2 Out of reach")
        XCTAssertTrue(app.staticTexts["Second"].firstMatch.exists, "Second did not come back")
        hold("First", "Move to Folder…"); sleep(2)
        app.buttons["Music"].firstMatch.tap()
        says("“First” Wasn’t Moved", "did not respond", "F3 Failed later")
        XCTAssertTrue(app.staticTexts["First"].firstMatch.exists, "First did not come back after the move")
        snap("F4 All back", app)
        if app.navigationBars.buttons["Subscriptions"].exists { app.navigationBars.buttons["Subscriptions"].firstMatch.tap() } else { app.navigationBars.buttons.firstMatch.tap() }
        sleep(2)
        open("Tuesday")
        hold("Third", "Delete"); sleep(6)
        snap("F5 Deleted", app)
        XCTAssertFalse(app.staticTexts["Third"].exists || app.alerts.firstMatch.exists, "A delete that worked did not just go")
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVAFailedDeleteComesBackAndSaysWhy() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that refuses") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }
        remote.press(.select); sleep(2)
        func trash(_ title: String, _ words: String, _ picture: String) {
            let video = app.buttons[title].firstMatch
            for _ in 0..<6 where !video.hasFocus { remote.press(.down); sleep(1) }
            for _ in 0..<6 where !video.hasFocus { remote.press(.up); sleep(1) }
            XCTAssertTrue(video.hasFocus, "\(title) can't be reached")
            remote.press(.select, forDuration: 1.5); sleep(2)
            let choice = app.descendants(matching: .any)["Move to Trash"].firstMatch
            for _ in 0..<6 where !choice.hasFocus { remote.press(.down); sleep(1) }
            remote.press(.select)
            XCTAssertTrue(app.alerts["“\(title)” Wasn’t Deleted"].waitForExistence(timeout: 40), "No alert for \(title)")
            snap(picture, app)
            XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists, "The alert does not say why")
            remote.press(.select); sleep(2)
            XCTAssertFalse(app.alerts.firstMatch.exists, "OK did not close it")
            XCTAssertTrue(app.buttons[title].firstMatch.exists, "\(title) did not come back")
        }
        trash("First", "permission", "F1 Refused")
        trash("Second", "can’t be reached", "F2 Out of reach")
        snap("F3 Both back", app)
    }
    #endif

    // REM  THE FOLDER TREE in Move to Folder (line 033). Needs the Test Mac of line 031, which deletes and moves nothing real.
    #if os(iOS)
    @MainActor
    func testMoveToFolderOpensAndCloses() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that refuses") }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.buttons["Subscriptions"].firstMatch.waitForExistence(timeout: 30), "No tabs")
        sleep(3)
        app.buttons["Subscriptions"].firstMatch.tap(); sleep(2)
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Monday' AND elementType IN {9, 48, 75}")).firstMatch.tap(); sleep(2)
        app.staticTexts["Second"].firstMatch.press(forDuration: 1.2); sleep(1)
        app.buttons["Move to Folder…"].firstMatch.tap(); sleep(2)
        snap("F1 Closed", app)
        let parent = app.buttons["New Videos"].firstMatch, child = app.buttons["Channel"].firstMatch
        XCTAssertTrue(parent.exists && !child.exists, "The folders do not start closed")
        let cell = app.cells.containing(.button, identifier: "New Videos").firstMatch
        cell.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -24, dy: 0)).tap(); sleep(1)
        snap("F2 Open", app)
        XCTAssertTrue(child.exists, "The arrow did not open the folder")
        cell.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -24, dy: 0)).tap(); sleep(1)
        XCTAssertFalse(child.exists, "The arrow did not close the folder")
        app.searchFields.firstMatch.tap(); app.typeText("chan"); sleep(1)
        snap("F3 Search", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Channel'")).firstMatch.tap(); sleep(4)
        snap("F4 Moved", app)
        XCTAssertFalse(app.navigationBars["Move to Folder"].exists, "Picking a folder did not close the sheet")
    }
    #endif

    #if os(tvOS)
    @MainActor
    func testTVMoveToFolderOneAtATime() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that refuses") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO"]
        app.launch()
        let tabs = app.tabBars.firstMatch, any = app.descendants(matching: .any)
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }
        remote.press(.select); sleep(2)
        func go(_ title: String) {
            let focused = NSPredicate(format: "label == %@ AND hasFocus == true", title)
            for _ in 0..<8 where !any.matching(focused).firstMatch.exists { remote.press(.down); sleep(1) }
            XCTAssertTrue(any.matching(focused).firstMatch.exists, "\(title) can't be reached")
        }
        go("Second")
        remote.press(.select, forDuration: 1.5); sleep(2)
        // The menu does not report its focus: Move to Trash is last, Move to Folder… just above it.
        for _ in 0..<10 { remote.press(.down) }
        sleep(1)
        remote.press(.up); sleep(1)
        snap("F0 Menu", app)
        remote.press(.select); sleep(2)
        snap("F1 Folders", app)
        XCTAssertFalse(any["Channel"].firstMatch.exists, "Every level shows at once")
        go("New Videos")
        remote.press(.select); sleep(2)
        snap("F2 One folder", app)
        XCTAssertTrue(any["Move to “New Videos”"].firstMatch.exists, "The open folder can't be picked")
        remote.press(.menu); sleep(2)
        XCTAssertTrue(any["Music"].firstMatch.exists, "Back did not go back one folder")
        go("New Videos")
        remote.press(.select); sleep(2)
        go("Channel")
        remote.press(.select); sleep(4)
        snap("F3 Moved", app)
        XCTAssertFalse(any["Channel"].firstMatch.exists, "Picking a folder did not close the sheet")
    }
    #endif

    // REM  SORTING'S BUTTONS (line 034): each at least 44 points and inside the screen, and one of each kind works.
    #if os(iOS)
    @MainActor
    func testSortingButtonsAreBigEnough() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac"]
        func openSorting() {
            app.launch()
            let gear = app.buttons["Settings"].firstMatch
            XCTAssertTrue(gear.waitForExistence(timeout: 30), "No Settings")
            sleep(2); gear.tap(); sleep(2)
            let sorting = app.buttons["Sorting"].firstMatch
            for _ in 0..<8 where !(sorting.exists && sorting.isHittable) { app.swipeUp(); sleep(1) }
            sorting.tap(); sleep(2)
        }
        openSorting()
        snap("F1 Audio", app)
        let screen = app.windows.firstMatch.frame
        func check(_ words: String) {
            let found = app.buttons.matching(NSPredicate(format: words)).allElementsBoundByIndex
            XCTAssertFalse(found.isEmpty, "None: \(words)")
            for b in found {
                let f = b.frame
                XCTAssertTrue(f.width > 43.9 && f.height > 43.9, "\(b.label) is \(f.width) by \(f.height)")
                XCTAssertTrue(f.minX >= 0 && f.maxX <= screen.maxX, "\(b.label) runs off the screen")
            }
        }
        check("label BEGINSWITH 'Move ' AND (label ENDSWITH ' up' OR label ENDSWITH ' down')")
        check("label CONTAINS 'orting by '")
        check("label BEGINSWITH 'Remove the '")
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move ' AND label ENDSWITH ' down'")).firstMatch, moved = first.label
        first.tap(); sleep(1)
        XCTAssertNotEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move ' AND label ENDSWITH ' down'")).firstMatch.label, moved, "Down did not move the row")
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove the '")).firstMatch
        for _ in 0..<12 where !remove.isHittable { app.swipeUp(); sleep(1) }
        snap("F2 Tree", app)
        let before = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove the '")).count
        remove.tap(); sleep(1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove the '")).count, before - 1, "Remove did nothing")
        // A fresh start: swiping back up to the top closes Settings.
        app.terminate()
        openSorting()
        app.buttons["Video"].firstMatch.tap(); sleep(1)
        snap("F3 Video", app)
        check("label BEGINSWITH 'Move ' AND (label ENDSWITH ' up' OR label ENDSWITH ' down')")
        for _ in 0..<14 where !app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove the '")).firstMatch.isHittable { app.swipeUp(); sleep(1) }
        snap("F4 Video tree", app)
        check("label BEGINSWITH 'Remove the '")
        app.swipeUp(); sleep(1)
        snap("F5 Video tree lower", app)
    }
    #endif

    // REM  TEXT SIZE (line 023): every tab, top to bottom, at the standard text size and at a very large one. The pictures are the check.
    #if os(iOS)
    @MainActor
    func testEveryTabAtTwoTextSizes() throws {
        for (name, size) in [("Standard", "UICTContentSizeCategoryL"), ("Huge", "UICTContentSizeCategoryAccessibilityXL")] {
            let app = XCUIApplication()
            app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "mac", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            XCTAssertTrue(app.buttons["Library"].firstMatch.waitForExistence(timeout: 30), "No tabs")
            sleep(3)
            let tabs = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label) : ["Media", "Library", "Subscriptions", "Theater", "Apple Music"]
            for tab in tabs {
                let button = app.buttons[tab].firstMatch
                guard button.exists, button.isHittable else { print("TAB not reachable:", tab); continue }
                button.tap(); sleep(2)
                snap("\(name) \(tab) 1", app)
                for n in 2...3 { app.swipeUp(); sleep(1); snap("\(name) \(tab) \(n)", app) }
            }
            // A day, a folder, a file's card, and Settings.
            func open(_ words: String, _ picture: String) {
                let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType IN {9, 48, 75}", words)).firstMatch
                for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp(); sleep(1) }
                guard row.exists, row.isHittable else { print("ROW not found:", words); return }
                row.tap(); sleep(2); snap("\(name) \(picture)", app)
            }
            app.buttons["Subscriptions"].firstMatch.tap(); sleep(1); open("Tuesday", "x1 Day")
            app.buttons["Library"].firstMatch.tap(); sleep(1); open("New Videos", "x2 Folder"); open("Channel", "x3 Files"); open("Boats", "x4 Card")
            app.swipeUp(); sleep(1); snap("\(name) x5 Card lower", app)
            app.buttons["Media"].firstMatch.tap(); sleep(1)
            let gear = app.buttons["Settings"].firstMatch
            if gear.exists { gear.tap(); sleep(2); for n in 1...6 { snap("\(name) x6 Settings \(n)", app); app.swipeUp(); sleep(1) } } else { print("ROW not found: Settings") }
            app.terminate()
        }
    }
    #endif

    // REM  PODCASTS IN SUBSCRIPTIONS (line 004, PodcastsView.swift): find a show by name, add it, remove one. The search is Apple's real
    // REM  directory, so this needs the internet; the library is the made-up "Test Mac", so nothing is downloaded.
    #if os(iOS)
    @MainActor
    func testPodcastsAreFoundAddedAndRemoved() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.staticTexts["From Test Mac"].waitForExistence(timeout: 30), "Needs the made-up library")
        app.buttons["Subscriptions"].firstMatch.tap()
        snap("1 Subscriptions", app)
        app.buttons["podcasts"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Remove Made-Up Show"].waitForExistence(timeout: 5), "The followed show is not listed")
        snap("2 Podcasts", app)
        audit("Podcasts", app)   // before the search: a row half under Apple's glass tab bar fails its contrast check
        app.buttons["Remove Made-Up Show"].tap()
        XCTAssertTrue(app.staticTexts["No podcasts yet."].waitForExistence(timeout: 5), "Remove did not remove it")
        let field = app.textFields["podcastName"]
        field.tap()
        field.typeText("Radiolab\n")
        let add = app.buttons["Add Radiolab"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20), "The search found nothing")
        snap("3 Found", app)
        add.tap()
        XCTAssertTrue(app.buttons["Added Radiolab"].firstMatch.waitForExistence(timeout: 5), "Add did not show at once")
        snap("4 Added", app)
    }
    #endif

    // REM  MODULES ON THE APPLE TV (line 003): the tab bar, every tab, then Settings → Modules: one off, one moved by press and hold.
    #if os(tvOS)
    // Subscriptions → Podcasts with the remote (line 004): the page opens, and Remove can be reached and pressed.
    @MainActor
    func testTVPodcasts() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch, remote = XCUIRemote.shared
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        func hasFocus(_ e: XCUIElement) -> Bool { e.exists && e.hasFocus }
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !hasFocus(subscriptionsTab(app)) { remote.press(.right); sleep(1) }
        remote.press(.down); sleep(1); remote.press(.down); sleep(1)
        snap("1 Subscriptions", app)
        remote.press(.select)
        let remove = app.buttons["Remove Made-Up Show"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Podcasts did not open")
        snap("2 Podcasts", app)
        for _ in 0..<6 where !hasFocus(remove) { remote.press(.down); sleep(1) }
        snap("3 On Remove", app)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["No podcasts yet."].waitForExistence(timeout: 5), "Remove did not remove it")
        snap("4 Removed", app)
    }

    // Listen Mode (line 010) follows the file by itself: a video, then an audio podcast, then the video again. The bar names the keys.
    @MainActor
    func testTVListenModeSwitchesItself() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO", "-tvListenModeChoice", "automatic"]
        app.launch()
        let tabs = app.tabBars.firstMatch, remote = XCUIRemote.shared
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<3 { remote.press(.down); sleep(1) }   // Check, Podcasts, Tuesday
        remote.press(.select); sleep(2)
        remote.press(.select)                              // Play All
        func keys(_ words: String) -> Bool {
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 4)
        }
        // Since line 027 a video plays in Apple's player, so none of our key lines show.
        XCTAssertFalse(keys("hold ◀︎"), "A video does not play in Apple's player")
        snap("1 Video", app)
        pressInBar("Next", app)
        XCTAssertTrue(keys("back 15 s"), "An audio podcast did not turn Listen Mode on")
        snap("2 Podcast", app)
        remote.press(.left, forDuration: 1)
        sleep(6)
        XCTAssertFalse(keys("hold ◀︎"), "Listen Mode stayed on for a video")
        snap("3 Video again", app)
    }

    // REM  APPLE'S PLAYER ON THE APPLE TV (line 027, TVApplePlayer.swift). Needs a Mac named "Test Mac" that streams a video with
    // REM  baked-in black bars and Spanish subtitles; without one it is skipped.
    @MainActor
    func testTVApplesPlayer() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that streams") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO", "-tvListenModeChoice", "automatic", "-playShuffle", "NO", "-playRepeat", "off"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }   // Check, Podcasts, Tuesday, Monday: two videos
        remote.press(.select); sleep(2)
        snap("0 Day", app)
        remote.press(.select); sleep(14)                   // Play All
        // Only the top of the picture, made small: Apple's bar fades in and out below it.
        func top() -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: 64 * 12)
            guard let image = XCUIScreen.main.screenshot().image.cgImage,
                  let part = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: image.height * 3 / 10)) else { return pixels }
            pixels.withUnsafeMutableBytes {
                CGContext(data: $0.baseAddress, width: 64, height: 12, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(),
                          bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(part, in: CGRect(x: 0, y: 0, width: 64, height: 12))
            }
            return pixels
        }
        // REM  Up to 12 seconds, not 2: the test movie's moving line is below this strip part of the time, and a playing video
        // REM  looked stopped (2026-12-08). A paused one has to hold still for all 12.
        func moves() -> Bool {
            let before = top()
            for _ in 0..<6 {
                sleep(2)
                if zip(before, top()).filter({ abs(Int($0) - Int($1)) > 12 }).count > 8 { return true }
            }
            return false
        }
        func stats() -> Bool { app.staticTexts["hold ▼ to hide"].exists }
        snap("1 Playing", app)
        XCTAssertTrue(moves(), "The video does not play")
        remote.press(.playPause); sleep(7)
        snap("2 Paused", app)
        XCTAssertFalse(moves(), "Play/Pause did not pause")
        remote.press(.playPause); sleep(6)
        XCTAssertTrue(moves(), "Play/Pause did not play again")
        remote.press(.down, forDuration: 1); sleep(1)
        snap("3 Stats", app)
        XCTAssertTrue(stats(), "Holding down does not show the stats")
        remote.press(.menu); sleep(1)
        XCTAssertFalse(stats(), "Back does not hide the stats")
        XCTAssertFalse(tabs.exists && tabs.isHittable, "Back left the player with the stats up")
        snap("4 Stats hidden", app)
        pressInBar("Next", app); sleep(8)
        snap("5 Second", app)
        pressInBar("Previous", app); sleep(8)
        snap("6 After Previous", app)
        // Subtitles on: Apple's whole picture with its lines. The first line shows from 1 to 4 seconds.
        pressInBar("Subtitles", app); sleep(1)
        snap("6a Subtitles menu", app)
        remote.press(.select); sleep(2)                    // On
        snap("6b Subtitles on", app)
        remote.press(.menu); sleep(1)
        pressInBar("Previous", app)
        var lines = false
        for n in 1...6 {
            let shot = XCUIScreen.main.screenshot()
            let a = XCTAttachment(screenshot: shot); a.name = "6c Lines \(n)"; a.lifetime = .keepAlways; add(a)
            let words = try wordsOn(shot)
            print("WORDS", words)
            if words.contains(where: { $0.localizedCaseInsensitiveContains("welcome") }) { lines = true }
            usleep(500_000)
        }
        XCTAssertTrue(lines, "The first subtitle line is missing")
        pressInBar("Subtitles", app); sleep(1)
        remote.press(.down); sleep(1); remote.press(.select); sleep(2)   // Off
        snap("6d Subtitles off", app)
        remote.press(.menu); sleep(1)
        // With the bar up, down moves through it and never rates.
        remote.press(.select); sleep(1); remote.press(.up); sleep(1); remote.press(.down); sleep(1)
        snap("7 Down in the bar", app)
        remote.press(.playPause); sleep(7)
        snap("8 Playing on", app)
        remote.press(.down); usleep(500_000)
        snap("9 Thumbs Down", app)
        sleep(6)
        remote.press(.menu); sleep(3)
        snap("10 Left the player", app)
        XCTAssertTrue(tabs.exists || app.buttons["Play All"].firstMatch.exists, "Back does not leave the player")
    }

    // REM  LINE 026, SIRI AND SHORTCUTS: a pick handed in the way Siri would (SiriShortcuts.swift) waits for the library, then
    // REM  plays in Apple's player with no tap. Needs the Test Mac.
    @MainActor
    func testTVSiriPickPlays() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that streams") }
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-siriPickForTests", "Subscriptions/2026 12 08/One - Third.mp4"]
        app.launch()
        sleep(16)
        snap("Siri pick", app)
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "The pick did not open the player")
        XCTAssertFalse(app.buttons["Play All"].firstMatch.exists, "Still on a list, not playing")
        sleep(4)
        snap("Siri pick later", app)
    }

    // The bar's own buttons with Media File Processing on: Shuffle and Repeat change, Move to Trash asks first, Thumbs Up moves on.
    @MainActor
    func testTVApplesBarButtons() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs a Test Mac that streams") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES", "-subscriptionsNewestFirst", "NO", "-tvListenModeChoice", "automatic", "-tvMediaProcessing", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }
        remote.press(.select); sleep(2)
        remote.press(.select); sleep(12)                   // Play All
        func playing(_ name: String) -> Bool { app.staticTexts[name].firstMatch.waitForExistence(timeout: 3) }
        pressInBar("Shuffle Off", app)
        XCTAssertTrue(app.cells["Shuffle On"].firstMatch.waitForExistence(timeout: 3), "Shuffle did not turn on")
        snap("1 Shuffle on", app)
        remote.press(.menu); sleep(1)
        pressInBar("Shuffle On", app); remote.press(.menu); sleep(1)
        pressInBar("Repeat Off", app)
        XCTAssertTrue(app.cells["Repeat All"].firstMatch.waitForExistence(timeout: 3), "Repeat did not change")
        remote.press(.menu); sleep(1)
        pressInBar("Move to Trash", app); sleep(1)
        snap("2 Trash asks", app)
        XCTAssertTrue(playing("One - First"), "The first click already trashed it")
        remote.press(.menu); sleep(1); remote.press(.menu); sleep(2)
        snap("3 Trash backed out", app)
        pressInBar("Thumbs Up", app); sleep(6)
        remote.press(.up); sleep(1)
        snap("4 After Thumbs Up", app)
        XCTAssertTrue(playing("Two - Second"), "Thumbs Up did not move to the next one")
    }

    /// Brings up Apple's bar and clicks one of its buttons.
    @MainActor
    private func pressInBar(_ name: String, _ app: XCUIApplication) {
        let remote = XCUIRemote.shared
        // Up brings the bar without pausing; up again goes to its buttons.
        remote.press(.up); sleep(1)
        if !app.cells[name].firstMatch.exists || !app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up); sleep(1) }
        let button = app.cells[name].firstMatch            // Apple's bar is made of cells
        if !button.exists { print("BAR", app.debugDescription) }
        XCTAssertTrue(button.exists, "\(name) is not in Apple's bar")
        for way in [XCUIRemote.Button.left, .right] { for _ in 0..<9 where !button.hasFocus { remote.press(way); usleep(400_000) } }
        snap("Bar on \(name)", app)
        XCTAssertTrue(button.hasFocus, "\(name) can't be reached with the remote")
        remote.press(.select); sleep(1)
    }

    // A day on the Apple TV (line 006): the sort menu opens with the remote and turns the day round.
    @MainActor
    func testTVDaySort() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch, remote = XCUIRemote.shared
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<4 where !subscriptionsTab(app).hasFocus { remote.press(.right); sleep(1) }
        for _ in 0..<4 { remote.press(.down); sleep(1) }   // Check, Podcasts, Tuesday, Monday
        remote.press(.select); sleep(2)
        snap("1 Day", app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Sort: Oldest First'")).firstMatch.waitForExistence(timeout: 5), "No sort menu")
        remote.press(.down); sleep(1); remote.press(.down); sleep(1)   // Shuffle All, Sort
        remote.press(.select); sleep(2)
        snap("2 Menu", app)
        remote.press(.down); sleep(1); remote.press(.select); sleep(2)
        snap("3 Newest first", app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Sort: Newest First'")).firstMatch.exists, "The menu did not turn the day round")
    }

    // REM  HIS BUG 2026-12-11, Living Room TV, build 364: a choice in Settings opened a blank page, and Back left the app. Now a
    // REM  menu (SettingPicker.swift): the page stays, and picking changes the row.
    @MainActor
    func testTVSettingsChoiceOpensAndPicks() throws {
        guard ProcessInfo.processInfo.environment["TEST_MAC"] != nil else { throw XCTSkip("Needs the Test Mac") }
        let app = XCUIApplication(), remote = XCUIRemote.shared
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        sleep(5)
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        for _ in 0..<3 { remote.press(.right); sleep(2) }
        func open(_ page: String) {
            let row = app.cells.matching(NSPredicate(format: "hasFocus == true AND label == %@", page)).firstMatch
            for _ in 0..<60 where !row.exists { remote.press(.down); usleep(500_000) }
            XCTAssertTrue(row.exists, "\(page) can't be reached")
            remote.press(.select); sleep(3)
        }
        open("Advanced"); open("Music Over Video")
        snap("F1 Music Over Video", app)
        remote.press(.select); sleep(2)                 // the first row: Behind a song
        snap("F2 Menu", app)
        XCTAssertFalse(app.tables["Empty list"].exists, "A blank page")
        remote.press(.up); sleep(1); remote.press(.up); sleep(1)   // off "Both, taking turns"
        remote.press(.select); sleep(2)
        snap("F3 Picked", app)
        remote.press(.menu); sleep(2)
        snap("F4 Back", app)
        XCTAssertEqual(app.state, .runningForeground, "Back left the app")
    }

    @MainActor
    func testTVModules() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        XCTAssertTrue(app.staticTexts["From Test Mac"].waitForExistence(timeout: 10), "Needs the made-up library")
        for name in ["Library", "Apple Music", "Settings"] { XCTAssertTrue(tabs.buttons[name].exists, "No \(name) tab") }
        XCTAssertTrue(subscriptionsTab(app).exists, "No Subscriptions tab")
        let remote = XCUIRemote.shared
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up) }
        snap("1 Library", app)
        remote.press(.right); sleep(2); snap("2 Subscriptions", app)
        remote.press(.right); sleep(2); snap("3 Apple Music", app)
        remote.press(.right); sleep(2); snap("4 Settings", app)
        remote.press(.down); sleep(1); remote.press(.select)
        let music = app.descendants(matching: .any)["module-appleMusic"].firstMatch
        XCTAssertTrue(music.waitForExistence(timeout: 5), "Settings → Modules did not open")
        snap("5 Modules", app)
        remote.press(.down); sleep(1)
        remote.press(.select, forDuration: 1.5)
        sleep(2)
        snap("6 Press and hold", app)
        XCTAssertTrue(app.descendants(matching: .any)["Move Up"].firstMatch.waitForExistence(timeout: 5), "Press and hold has no Move Up")
        remote.press(.select); sleep(2)
        snap("7 Moved", app)
    }
    #endif

    // REM  CHECK FOR NEW VIDEOS (052), 2026-12-08: the button, the result in words, and the spinner while it runs. Only on the
    // REM  made-up library "Test Mac", whose last check brought 3 videos: on a real one, the button would really ask.
    #if os(iOS)
    @MainActor
    func testCheckForNewVideosSaysWhatCameIn() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]
        app.launch()
        XCTAssertTrue(app.staticTexts["From Test Mac"].waitForExistence(timeout: 30), "Needs the made-up library")
        let check = app.buttons["refreshSubscriptions"]
        app.buttons["Subscriptions"].firstMatch.tap()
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
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]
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
        // One ask, not two (his word 2026-12-09): the button is the answer.
        trash.tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "Move to Trash asked a second time")
        XCTAssertTrue(app.navigationBars["Channel"].waitForExistence(timeout: 5), "The page stayed on a file that is gone")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The trashed file is still listed")
        snap("5 Gone", app)
    }
    #endif

    #if !os(tvOS)
    // REM  AMBER 001.13 / 002.2, coded 2026-11-07 at his "yes start 001.13": Settings has a Local Network section with a
    // REM  status line and an Access Local Network button, reachable with no eyes (identifiers) and passing Apple's audit.
    // REM  ⚠️ The Simulator never asks for Local Network (only real devices enforce it), so the "off" path can't be shown
    // REM  here — this checks the section, the button, and that nothing on the Settings sheet fails the audit.
    @MainActor
    func testLocalNetworkSettingsSection() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launchArguments += ["-librarySource", "mac"]   // past the 004.1 setup question
        app.launch()
        // REM  Settings is the gear on every module since 2026-12-08 (line 003); before, it was the last swiped page.
        let gear = app.buttons["settingsGear"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 30), "No Settings gear")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "The gear did not open Settings")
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
                // Apple's own glass Done button, black on near-white: the audit misreads the glass (seen 2026-12-08).
                return issue.auditType == .contrast && issue.element?.label == "Done"
            }
        } catch {
            XCTFail("Accessibility audit failed on Settings: \(error)")
        }
    }
    #endif

    // REM  LINE 011.05: CryoTunes Stations is a section in the Apple Music tab, reachable with the remote; a category opens its
    // REM  stations (Popular Hits by year, Sound Machine with Household Sounds). The simulator has no Apple Music subscription,
    // REM  so a pick is expected to end in the alert that says why — never in something else playing.
    #if os(tvOS)
    @MainActor
    func testTVCryoTunesStations() throws {
        let app = XCUIApplication(), remote = XCUIRemote.shared
        func on(_ label: String) -> Bool {
            app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND label CONTAINS %@", label)).firstMatch.exists
        }
        func shot(_ name: String) {
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
        }
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 30), "No tab bar")
        let musicTab = tabs.buttons["Apple Music"].firstMatch
        for _ in 0..<6 where !tabs.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists { remote.press(.up); sleep(1) }
        for _ in 0..<8 where !musicTab.hasFocus { remote.press(.right); sleep(1) }
        XCTAssertTrue(musicTab.hasFocus, "The Apple Music tab can't be reached")
        remote.press(.down); sleep(4)
        let any = app.descendants(matching: .any)
        let hits = any["cryo-Popular Hits"].firstMatch
        XCTAssertTrue(hits.waitForExistence(timeout: 30), "No CryoTunes Stations section")
        shot("C1 Apple Music page")
        for _ in 0..<8 where !on("Popular Hits") { remote.press(.down); sleep(1) }
        XCTAssertTrue(on("Popular Hits"), "Popular Hits can't be reached")
        shot("C2 CryoTunes Stations")
        remote.press(.select); sleep(3)
        XCTAssertTrue(any["cryo-station-1996"].firstMatch.waitForExistence(timeout: 10), "Popular Hits has no year channels")
        shot("C3 Popular Hits")
        for _ in 0..<14 { remote.press(.down) }
        sleep(2)
        shot("C4 Popular Hits lower")
        remote.press(.menu); sleep(3)
        let sound = any["cryo-Sound Machine"].firstMatch
        for _ in 0..<8 where !on("Sound Machine") { remote.press(.down); sleep(1) }
        XCTAssertTrue(on("Sound Machine"), "Sound Machine can't be reached")
        remote.press(.select); sleep(3)
        XCTAssertTrue(any["cryo-station-Infinite Rain"].firstMatch.waitForExistence(timeout: 10), "Sound Machine has no stations")
        shot("C5 Sound Machine")
        for _ in 0..<14 { remote.press(.down) }
        sleep(2)
        shot("C6 Household Sounds")
        for _ in 0..<20 where !on("Infinite Rain") { remote.press(.up); sleep(1) }
        XCTAssertTrue(on("Infinite Rain"), "Infinite Rain can't be reached")
        remote.press(.select)
        sleep(1)
        shot("C6b Just picked")
        // No Apple Music account here: the pick must end in the alert that says why, on top of this list.
        let said = app.alerts["Apple Music Didn't Play"].firstMatch.waitForExistence(timeout: 30)
        shot("C7 After a pick")
        XCTAssertTrue(said || app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Infinite Rain'")).count > 0,
                      "A pick neither played nor said why")
    }
    #endif

    #if os(iOS)
    // REM  AMBER 004.1 — his word 2026-11-06 + his ruling 2026-11-09 "videos i put on my self should play and be copied to the
    // REM  lyceum" (MyVideos.swift). The setup question shows; Only This iPhone opens the device screen with Your Videos and
    // REM  both Add buttons; its Settings has Where Mediaworks Looks and NOT the Your Mac section; Apple's audit on each screen.
    @MainActor
    func testLibrarySourceSetupAndYourVideos() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES"]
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

    // REM  LINE 027 — Apple's player on iPhone and iPad (PlayerScreen.swift). Needs "Test Movie A.mp4" (wide, two sounds, two
    // REM  subtitles), "Test Movie B.mp4" and "Test Song.m4a" in Documents/Synced; skipped without them.
    // REM  024 and 025: leaving the app keeps the video in Apple's small window, and the Lock Screen names it. The pictures are the
    // REM  check for both; the app coming back still playing is checked here. A simulator may have no Picture in Picture.
    @MainActor
    func testLeavingKeepsPlaying() throws {
        let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "device"]
        app.launch()
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Movie A'")).firstMatch
        try XCTSkipUnless(movie.waitForExistence(timeout: 15), "The test movies are not on this simulator")
        movie.tap()
        XCTAssertTrue(app.navigationBars["Test Movie A"].waitForExistence(timeout: 10), "The player did not open")
        sleep(5)
        snapScreen("L1 Playing")
        XCUIDevice.shared.press(.home)
        sleep(4)
        snapScreen("L2 Home Screen")
        // The Lock Screen, pulled down from the top left. (A simulator's Control Center is empty.)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002)).press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
        sleep(3)
        snapScreen("L3 Lock Screen")
        print("BUTTONS names it:", home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test Movie A'")).firstMatch.exists)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(4)
        snapScreen("L4 Back in the app")
        XCTAssertTrue(app.navigationBars["Test Movie A"].exists, "The player was gone on coming back")
    }

    /// His 2026-12-11: on the iPhone Duo a video opens straight into Apple's full screen, and leaving it shows our six.
    @MainActor
    func testDuoOpensFullScreen() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "device"]
        app.launch()
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Movie A'")).firstMatch
        try XCTSkipUnless(movie.waitForExistence(timeout: 15), "The test movies are not on this simulator")
        movie.tap()
        sleep(8)
        snapScreen("D1 Opened")
        XCTAssertFalse(app.buttons["Thumbs Up"].exists && app.buttons["Thumbs Up"].isHittable, "The video did not open full screen")
        checkMoving("opened")
        let leave = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'exit full screen' OR label CONTAINS[c] 'leave full screen' OR label == 'Close' OR label == 'Done'")).firstMatch
        for _ in 0..<3 where !(leave.exists && leave.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            _ = leave.waitForExistence(timeout: 2)
        }
        snapScreen("D2 Controls")
        leave.tap()
        XCTAssertTrue(app.buttons["Thumbs Up"].waitForExistence(timeout: 5), "Leaving full screen did not show our buttons")
        sleep(3)
        snapScreen("D3 Left full screen")
        checkMoving("after full screen")
        app.buttons["Next"].tap()
        sleep(5)
        snapScreen("D4 Next")
        XCTAssertTrue(app.buttons["Thumbs Up"].isHittable, "Next went back to full screen")
        checkMoving("Next")
    }

    @MainActor
    func testApplesPlayer() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "device"]
        app.launch()
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Movie A'")).firstMatch
        try XCTSkipUnless(movie.waitForExistence(timeout: 15), "The test movies are not on this simulator")
        movie.tap()
        XCTAssertTrue(app.navigationBars["Test Movie A"].waitForExistence(timeout: 10), "The player did not open")
        // All six in the bottom bar, every one on screen: no "…" menu.
        let six = ["Previous", "Next", "Thumbs Up", "Thumbs Down", "Shuffle", "Repeat"]
        func checkSix(_ place: String) {
            for name in six {
                let button = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND (elementType == 9 OR elementType == 40 OR elementType == 41)", name)).firstMatch
                XCTAssertTrue(button.exists && button.isHittable, "\(name) is not on screen (\(place))")
            }
        }
        sleep(3)
        snap("1 Player", app)
        checkSix("player")
        checkNames("video", app)
        app.buttons["Next"].tap()
        XCTAssertTrue(app.navigationBars["Test Movie B"].waitForExistence(timeout: 10), "Next did not play the next one")
        // Past 3 seconds, Previous starts this one over, and a second press goes back.
        app.buttons["Previous"].tap()
        if !app.navigationBars["Test Movie A"].waitForExistence(timeout: 2) { app.buttons["Previous"].tap() }
        XCTAssertTrue(app.navigationBars["Test Movie A"].waitForExistence(timeout: 10), "Previous did not go back")
        sleep(3)
        snapScreen("2a After Previous")
        sleep(2)
        snapScreen("2b Two seconds later")
        // An iPhone, or a closed Duo: an open Duo is wider than 500 points and is left to Apple's player.
        let start = app.windows.firstMatch.frame
        let narrow = start.width < start.height && start.width < 500
        print("BUTTONS window", start)
        // A tap shows Apple's controls. They hide again in seconds, so nothing comes between this and Full Screen.
        // REM  Never in the middle: Apple's pause button is there, and a second tap paused the video (2026-12-08).
        let full = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'enter full screen'")).firstMatch
        for _ in 0..<6 where !full.exists {
            app.otherElements["Video"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            _ = full.waitForExistence(timeout: 2)
        }
        full.tap()
        sleep(6)        // Apple's controls have faded by then, so only the picture can change
        snapScreen("3 Full screen")
        checkMoving("in full screen")
        let window = app.windows.firstMatch.frame
        if UIDevice.current.userInterfaceIdiom == .phone, narrow { XCTAssertGreaterThan(window.width, window.height, "A wide video did not turn sideways") }
        let leave = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'exit full screen' OR label CONTAINS[c] 'leave full screen' OR label == 'Close' OR label == 'Done'")).firstMatch
        for _ in 0..<3 where !(leave.exists && leave.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            _ = leave.waitForExistence(timeout: 2)
        }
        leave.tap()
        XCTAssertTrue(app.navigationBars["Test Movie A"].waitForExistence(timeout: 5))
        sleep(3)
        snapScreen("4 Back")
        checkMoving("after full screen")
        checkSix("after full screen")
        let back = app.windows.firstMatch.frame
        if narrow, UIDevice.current.userInterfaceIdiom == .phone { XCTAssertLessThan(back.width, back.height, "The app stayed sideways") }
    }

    /// Line 022: Apple's own menu offers the video's subtitles and audio languages.
    @MainActor
    func testSubtitlesMenu() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "device"]
        app.launch()
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Movie A'")).firstMatch
        try XCTSkipUnless(movie.waitForExistence(timeout: 15), "The test movies are not on this simulator")
        movie.tap()
        XCTAssertTrue(app.navigationBars["Test Movie A"].waitForExistence(timeout: 10), "The player did not open")
        sleep(5)
        let menu = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'subtitle' OR label CONTAINS[c] 'language' OR label CONTAINS[c] 'more' OR label CONTAINS[c] 'options'")).firstMatch
        // Apple's controls fade in seconds, so the menu button is tapped the moment it is there, and tried again if it was missed.
        for _ in 0..<6 where !app.buttons["Audio Track"].exists {
            if !menu.exists {
                app.otherElements["Video"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
                _ = menu.waitForExistence(timeout: 2)
            }
            if menu.exists { menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); _ = app.buttons["Audio Track"].waitForExistence(timeout: 2) }
        }
        XCTAssertTrue(app.buttons["Audio Track"].waitForExistence(timeout: 3), "No audio languages in Apple's menu")
        snapScreen("Menu")
        app.buttons["Subtitles"].tap()
        let language = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Language'")).firstMatch
        XCTAssertTrue(language.waitForExistence(timeout: 3), "Apple's Subtitles menu has no Language")
        language.tap()
        let spanish = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Spanish' OR label CONTAINS[c] 'Español'")).firstMatch
        let offered = spanish.waitForExistence(timeout: 3)
        snapScreen("Menu subtitles")
        XCTAssertTrue(offered, "The Spanish subtitles are not offered: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        spanish.tap()
        sleep(2)
        snapScreen("Spanish picked")
        // On an iPhone Apple's menu stays open after the pick, and the next tap only closes it.
        for _ in 0..<3 where language.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.2)).tap(); sleep(1) }
        XCTAssertFalse(language.exists, "Apple's Subtitles menu did not close")
        // Previous starts the movie over; its first line, "Hola there & welcome", shows from 1 to 4 seconds.
        // REM  SIX TIMES, AND THE WORDS ARE READ OFF THE SCREEN: the line went missing in about half the tries, and a single
        // REM  screenshot nobody read passed this test (2026-12-08).
        for n in 1...6 {
            sleep(5)
            app.buttons["Previous"].tap()
            usleep(800_000)
            let shot = XCUIScreen.main.screenshot()
            let picture = XCTAttachment(screenshot: shot)
            picture.name = "Start \(n)"
            picture.lifetime = .keepAlways
            add(picture)
            let words = try wordsOn(shot)
            print("BUTTONS start \(n):", words)
            XCTAssertTrue(words.contains { $0.localizedCaseInsensitiveContains("welcome") }, "Start \(n): the first subtitle line is missing")
        }
        // The second line, "Esta crosses the six second mark", shows from 5 to 9 seconds.
        sleep(3)
        snapScreen("Spanish second line")
    }

    /// The picture changes over two seconds, so the video is playing.
    private func checkMoving(_ place: String) {
        let before = XCUIScreen.main.screenshot().pngRepresentation
        sleep(2)
        XCTAssertNotEqual(before, XCUIScreen.main.screenshot().pngRepresentation, "The video is not playing (\(place))")
        snapScreen("Moving \(place)")
    }

    private func snapScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A song keeps its own screen (E-012.1), with the same six below.
    @MainActor
    func testASongKeepsItsScreen() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-iconBadgeAsked", "YES", "-librarySource", "device"]
        app.launch()
        let song = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test Song'")).firstMatch
        try XCTSkipUnless(song.waitForExistence(timeout: 15), "The test song is not on this simulator")
        song.tap()
        XCTAssertTrue(app.navigationBars["Test Song"].waitForExistence(timeout: 10), "The player did not open")
        sleep(3)
        snap("Song", app)
        XCTAssertTrue(app.buttons["Back 10 Seconds"].exists && app.buttons["Forward 10 Seconds"].exists, "The song has no screen of its own")
        // Line 035: the slider speaks in time, and everything has a name.
        let spoken = app.sliders.firstMatch.value as? String ?? ""
        print("BUTTONS slider says: \(spoken)")
        XCTAssertTrue(spoken.contains("second") || spoken.contains("minute"), "The slider does not say the time: \(spoken)")
        checkNames("song", app)
        checkMoving("behind a song")
        app.buttons["Close"].tap()
        XCTAssertTrue(song.waitForExistence(timeout: 5), "Close did not go back to the list")
    }

    /// Line 035: Voice Control and VoiceOver can only use what has a name. Apple's audit, and every button, switch and slider.
    private func checkNames(_ screen: String, _ app: XCUIApplication) {
        for kind in [app.buttons, app.switches, app.sliders] {
            for one in kind.allElementsBoundByIndex where one.exists && one.isHittable {
                XCTAssertFalse(one.label.isEmpty, "Something on the \(screen) screen has no name: \(one.frame)")
            }
        }
        do { try app.performAccessibilityAudit(for: [.sufficientElementDescription]) } catch { XCTFail("Names on the \(screen) screen: \(error)") }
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
        app.launchArguments += ["-iconBadgeAsked", "YES"]
        app.launch()
        let status = app.outlines.staticTexts["Status"].firstMatch   // the sidebar, since line 003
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

    #if os(tvOS)
    /// Its name ends with the unwatched count.
    private func subscriptionsTab(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.firstMatch.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Subscriptions'")).firstMatch
    }
    #endif

    /// The text a person would read on the screen.
    private func wordsOn(_ shot: XCUIScreenshot) throws -> [String] {
        guard let image = shot.image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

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
