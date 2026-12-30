import XCTest

/// Run on a dedicated simulator with Release. Only shipped handbook pages are used for store art.
@MainActor
final class StoreScreensTests: XCTestCase {
    private let app = XCUIApplication()

    private var direct: XCUIElement { app.descendants(matching: .any).matching(identifier: "detail.direct").firstMatch }

    private func hit(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = app.buttons.matching(identifier: id).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 6), id, file: file, line: line)
        control.tap()
    }

    private func tab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
    }

    private func capture(_ name: String) throws {
        let attachment = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func open() throws {
        continueAfterFailure = false
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        try XCTSkipUnless(name.contains("AIReading CN 1.3"), "仅允许在专属国区模拟器中运行")
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }

    private func toggle(_ id: String) {
        let item = app.switches[id].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 6),id)
        (item.switches.firstMatch.exists ? item.switches.firstMatch : item).tap()
    }

    func testChineseFlow() throws {
        try open()
        if app.buttons["consent.online"].waitForExistence(timeout: 3) {
            try capture("Consent")
            toggle("consent.catalog")
            hit("consent.online")
        }
        hit("filter.人物动态")
        let link = app.descendants(matching: .any).matching(identifier: "authors.original.article").firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["authors.refresh"].waitForExistence(timeout: 15))
        try capture("RealPeople")
        hit("authors.directory")
        let follow = app.buttons["directory.follow.yiqixing"].firstMatch
        XCTAssertTrue(follow.waitForExistence(timeout: 6))
        if follow.value as? String != "已关注" { follow.tap() }
        XCTAssertEqual(follow.value as? String,"已关注")
        try capture("Directory")
        hit("authors.done")
        app.segmentedControls.buttons["已关注"].tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["follow.tangqiao"].firstMatch.exists)
        try capture("Following")
        if app.buttons["authors.add"].firstMatch.exists { hit("authors.add") }
        XCTAssertTrue(app.buttons["authors.remove"].firstMatch.waitForExistence(timeout: 4))
        link.tap()
        let browser = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 12))
        sleep(3)
        try capture("Original")
        app.activate()
        hit("authors.status")
        try capture("AuthorStatus")
        hit("authors.done")
        hit("authors.refresh")
        XCTAssertTrue(app.staticTexts["authors.result"].firstMatch.waitForExistence(timeout: 22))
        hit("filter.资讯")
        XCTAssertTrue(app.buttons["story.card"].firstMatch.waitForExistence(timeout: 8))
        try capture("RealNews")
        hit("filter.视频")
        XCTAssertTrue(app.buttons["story.card"].firstMatch.waitForExistence(timeout: 6))
        try capture("RealVideo")
        tab("清单")
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 6))
        try capture("RealList")
        tab("设置")
        hit("settings.updates")
        try capture("CatalogStatus")
        app.terminate()
        app.launch()
        hit("filter.人物动态")
        app.segmentedControls.buttons["已关注"].tap()
        XCTAssertTrue(app.buttons["authors.remove"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(app.buttons["follow.yiqixing"].firstMatch.value as? String,"已关注")
        try capture("Restored")
    }

    func testHandbookScreens() throws {
        try open()
        if app.buttons["consent.local"].waitForExistence(timeout: 3) { hit("consent.local") }
        hit("filter.资讯")
        try capture("CN01-Discover")
        hit("story.card")
        XCTAssertTrue(app.buttons["detail.save"].waitForExistence(timeout: 4))
        XCTAssertFalse(direct.exists)
        try capture("CN02-Detail")
        hit("detail.save")
        hit("detail.close")
        hit("filter.视频")
        try capture("CN03-Video")
        hit("story.card")
        XCTAssertTrue(app.buttons["detail.save"].waitForExistence(timeout: 4))
        XCTAssertFalse(direct.exists)
        sleep(4)
        try capture("CN04-Lesson")
        hit("detail.close")
        tab("清单")
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 6))
        try capture("CN05-List")
        tab("智能整理")
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 4))
        try capture("CN06-Guide")
        tab("设置")
        hit("settings.preferences")
        XCTAssertTrue(app.buttons["topic.机器人"].waitForExistence(timeout: 4))
        try capture("CN07-Preferences")
        app.navigationBars.buttons.firstMatch.tap()
        hit("settings.privacy")
        XCTAssertTrue(app.navigationBars["隐私政策与数据管理"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        tab("发现")
        hit("filter.人物动态")
        hit("authors.directory")
        try capture("LocalDirectory")
        hit("authors.done")
        app.terminate()
        app.launch()
        tab("清单")
        app.segmentedControls.buttons["收藏"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 6))
    }

    func testRevoke() throws {
        try open()
        if app.buttons["consent.online"].waitForExistence(timeout: 3) {
            try capture("ConsentSE")
            hit("consent.online")
        }
        hit("filter.人物动态")
        let link = app.descendants(matching: .any).matching(identifier: "authors.original.article").firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 22))
        try capture("PeopleSE")
        hit("authors.directory")
        hit("directory.follow.yiqixing")
        hit("authors.done")
        app.segmentedControls.buttons["已关注"].tap()
        XCTAssertTrue(app.buttons["follow.yiqixing"].firstMatch.waitForExistence(timeout: 9))
        try capture("FollowingSE")
        tab("设置")
        hit("settings.sources")
        toggle("sources.online")
        app.terminate()
        app.launch()
        hit("filter.人物动态")
        XCTAssertTrue(app.buttons["authors.setup"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["follow.yiqixing"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(link.exists)
        try capture("RevokedCache")
    }
}
