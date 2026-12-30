import XCTest

@MainActor
final class PeopleFlowTests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() { super.setUp(); continueAfterFailure = false }

    private func launch(_ args: [String] = []) {
        app.launchArguments = ["-UITest", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + args
        app.launch()
    }

    private func hit(_ id: String, timeout: Double = 8) {
        let control = app.buttons.matching(identifier: id).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: timeout), "Missing button \(id)")
        control.tap()
    }
    private func shot(_ title: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = title
        item.lifetime = .keepAlways
        add(item)
    }
    private func toggle(_ id: String) {
        let item = app.switches[id].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 6))
        (item.switches.firstMatch.exists ? item.switches.firstMatch : item).tap()
    }
    private func openAuthors() {
        hit("filter.人物动态")
        XCTAssertTrue(app.buttons["authors.directory"].waitForExistence(timeout: 8))
    }
    private func find(_ name: String) {
        hit("search")
        let field = app.textFields["discover.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
    }
    func testMirrorConsentAndOfflineFailure() {
        launch(["-CleanTest", "-SimulateOffline", "-OpenPeople"])
        hit("consent.online")
        hit("mirror.enable")
        hit("取消")
        hit("mirror.enable")
        hit("我已满 18 岁，开启镜像")
        XCTAssertTrue(app.staticTexts["authors.result"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["mirror.enable"].exists)
        XCTAssertFalse(app.buttons["mirror.read"].exists)
        hit("authors.status")
        toggle("mirror.toggle")
        hit("authors.done")
        XCTAssertTrue(app.buttons["mirror.enable"].waitForExistence(timeout: 8))
        app.terminate()
        launch(["-SimulateOffline", "-OpenPeople"])
        XCTAssertTrue(app.buttons["mirror.enable"].waitForExistence(timeout: 8))
    }

    func testLiveAuthorsAndPersistence() throws {
        launch(["-CleanTest"])
        shot("01-first-launch")
        hit("consent.online")
        openAuthors()
        hit("authors.enableSocial")
        toggle("authors.social")
        hit("我已满 18 岁，开启")
        hit("authors.done")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "authors.original.social").firstMatch.waitForExistence(timeout: 40))
        shot("02-live")
        hit("authors.status")
        shot("03-source-status")
        hit("authors.done")
        app.segmentedControls.buttons["已关注"].firstMatch.tap()
        shot("04-empty")
        app.segmentedControls.buttons["全部"].firstMatch.tap()
        find("thsottiaux")
        hit("follow.thibault-sottiaux")
        shot("05-search-tibo")
        hit("取消")
        find("Simon")
        hit("follow.simon-willison")
        hit("取消")
        app.segmentedControls.buttons["已关注"].firstMatch.tap()
        shot("06-following")
        hit("authors.refresh")
        XCTAssertTrue(app.staticTexts["authors.result"].waitForExistence(timeout: 40))
        shot("07-refresh")
        app.descendants(matching: .any).matching(identifier: "authors.original.social").firstMatch.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 12))
        _ = safari.webViews.firstMatch.waitForExistence(timeout: 8)
        Thread.sleep(forTimeInterval: 14)
        shot("08-original")
        app.activate()
        app.terminate()
        launch(["-SimulateOffline"])
        openAuthors()
        app.segmentedControls.buttons["已关注"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "authors.original.social").firstMatch.waitForExistence(timeout: 8))
        hit("authors.refresh")
        XCTAssertTrue(app.staticTexts["authors.result"].waitForExistence(timeout: 8))
        shot("09-offline")
        hit("authors.directory")
        let tibo = app.buttons["follow.thibault-sottiaux"]
        XCTAssertTrue(tibo.waitForExistence(timeout: 8))
        XCTAssertEqual(tibo.value as? String, "已关注")
        tibo.tap()
        XCTAssertEqual(tibo.value as? String, "未关注")
        shot("10-unfollow")
        app.terminate()
        launch(["-SimulateOffline"])
        openAuthors()
        hit("authors.directory")
        XCTAssertTrue(tibo.waitForExistence(timeout: 8))
        XCTAssertEqual(tibo.value as? String, "未关注")
        hit("authors.done")
        app.tabBars.buttons["设置"].tap()
        hit("settings.sources")
        toggle("sources.online")
        app.tabBars.buttons["发现"].tap()
        XCTAssertTrue(app.buttons["authors.setup"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "authors.original.social").firstMatch.exists)
        shot("11-off")
    }
    func testLargeTextLocalChoice() {
        launch(["-CleanTest"])
        hit("consent.local")
        openAuthors()
        shot("12-local")
        hit("authors.directory")
        shot("13-directory")
        hit("follow.sam-altman")
        hit("authors.done")
        app.terminate()
        launch()
        openAuthors()
        hit("authors.directory")
        XCTAssertEqual(app.buttons["follow.sam-altman"].value as? String, "已关注")
    }
}