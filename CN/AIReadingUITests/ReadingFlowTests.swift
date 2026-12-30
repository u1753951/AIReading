import XCTest

@MainActor
final class ReadingFlowTests: XCTestCase {
    private let app = XCUIApplication()

    private func open(clean: Bool, options: [String] = []) {
        app.launchArguments = ["-UITest", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + (clean ? ["-CleanTest"] : []) + options
        app.launch()
        if clean && app.buttons["consent.local"].waitForExistence(timeout: 8) {
            app.buttons["consent.local"].tap()
        }
        XCTAssertTrue(app.buttons["story.card"].firstMatch.waitForExistence(timeout: 32))
        XCTAssertTrue(app.buttons["sync.details"].waitForExistence(timeout: 34))
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ id: String) {
        let control = app.buttons.matching(identifier: id).firstMatch
        XCTAssertTrue(control.exists || control.waitForExistence(timeout: 6), "Missing \(id)")
        control.tap()
    }

    private func tab(_ name: String) {
        let button = app.tabBars.buttons[name]
        XCTAssertTrue(button.exists || button.waitForExistence(timeout: 5))
        button.tap()
    }

    func testOfflineMarkPersistenceAndSources() {
        continueAfterFailure = false
        open(clean: true, options: ["-SimulateOffline"])
        tap("story.card")
        tap("detail.save")
        tap("detail.later")
        tap("detail.close")
        app.terminate()
        open(clean: false, options: ["-SimulateOffline"])
        tab("清单")
        app.segmentedControls.buttons["稍后"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 3))
        app.segmentedControls.buttons["收藏"].tap()
        tap("story.row")
        tap("detail.read")
        tap("detail.close")
        app.segmentedControls.buttons["已读"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 3))
        tab("发现")
        tap("filter.人物动态")
        XCTAssertTrue(app.buttons["authors.directory"].firstMatch.waitForExistence(timeout: 4))
        tab("设置")
        tap("settings.sources")
        let source = app.switches["source.mlTalks"].firstMatch
        XCTAssertTrue(source.exists)
        let toggle = source.switches.firstMatch.exists ? source.switches.firstMatch : source
        let value = toggle.value as? String
        toggle.tap()
        XCTAssertNotEqual(value, toggle.value as? String)
    }
}
