import XCTest

@MainActor
final class ReadingFlowTests: XCTestCase {
    private let app = XCUIApplication()

    private func open(clean: Bool, options: [String] = []) {
        app.launchArguments = ["-UITest", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + (clean ? ["-CleanTest"] : []) + options
        app.launch()
        if clean && app.buttons["consent.online"].waitForExistence(timeout: 8) {
            app.buttons["consent.online"].tap()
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

    func testBVideoHandoffAndForegroundRefresh() async throws {
        continueAfterFailure = false
        open(clean: true, options: ["-ResumeNextDay"])
        let stamp = try XCTUnwrap(app.buttons["sync.details"].value as? String)
        tap("filter.视频")
        let video = app.buttons.matching(NSPredicate(format:"identifier == 'story.card' AND label CONTAINS 'B 站 · '")).firstMatch
        for _ in 0..<8 where !video.exists || !video.isHittable { app.swipeUp() }
        XCTAssertTrue(video.waitForExistence(timeout: 6))
        let title = video.label
        video.tap()
        let external = app.descendants(matching: .any).matching(identifier: "detail.direct").firstMatch
        XCTAssertTrue(external.waitForExistence(timeout: 5))
        XCTAssertTrue(external.label.contains("B 站"), external.label)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        external.tap()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15))
        print("LINK mobile Safari foreground | \(title)")
        _ = safari.webViews.firstMatch.waitForExistence(timeout: 12)
        let page = safari.webViews.firstMatch
        let loaded = page.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "立即播放", "哔哩哔哩")).firstMatch
        print("LINK Bilibili page text=\(loaded.waitForExistence(timeout: 12))")
        try await Task.sleep(for: .seconds(1))
        capture("10-browser-handoff")
        app.activate()
        tap("detail.close")
        XCTAssertTrue(app.buttons["sync.details"].waitForExistence(timeout: 32))
        let newStamp = try XCTUnwrap(app.buttons["sync.details"].value as? String)
        print("RESUME \(stamp) -> \(newStamp)")
        XCTAssertNotEqual(stamp, newStamp)
        tab("设置")
        tap("settings.updates")
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["任务注册"].exists)
        capture("11-background")
    }

    func testReadAndPersistRealFeeds() async throws {
        continueAfterFailure = false
        open(clean: true)
        XCTAssertTrue(app.buttons["queue.remove"].firstMatch.waitForExistence(timeout: 5))
        let sync = app.buttons["sync.details"]
        let lastCheck = try XCTUnwrap(sync.value as? String)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.28))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.84))
        start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.45)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(sync.waitForExistence(timeout: 34))
        let refreshed = try XCTUnwrap(sync.value as? String)
        print("PULL \(lastCheck) -> \(refreshed)")
        XCTAssertNotEqual(lastCheck, refreshed)
        try await Task.sleep(for: .seconds(2))
        capture("01-home")
        tap("filter.资讯")
        XCTAssertTrue(app.buttons["story.card"].firstMatch.exists)
        tap("filter.视频")
        let card = app.buttons["story.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("视频"))
        capture("02-videos")
        tab("清单")
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 5))
        capture("03-reading-list")
        tab("智能整理")
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 5))
        capture("04-local-guide")
        app.segmentedControls.buttons["10 分钟"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["10 分钟"].isSelected)
        tab("设置")
        capture("05-settings")
        tap("settings.model")
        XCTAssertTrue(app.buttons["model.enable"].waitForExistence(timeout: 5))
        capture("06-connection")
        app.navigationBars.buttons.firstMatch.tap()
        tap("settings.sources")
        let source = app.switches["source.openai"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        let switchButton = source.switches.firstMatch.exists ? source.switches.firstMatch : source
        let wasOn = switchButton.value as? String
        switchButton.tap()
        XCTAssertNotEqual(wasOn, switchButton.value as? String)
        switchButton.tap()
        app.navigationBars.buttons.firstMatch.tap()
        tap("settings.preferences")
        tap("topic.机器人")
        tap("topic.机器人")
        app.navigationBars.buttons.firstMatch.tap()
        tab("发现")
        tap("filter.视频")
        let selected = app.buttons["story.card"].firstMatch
        let label = selected.label
        selected.tap()
        XCTAssertTrue(app.buttons["detail.save"].waitForExistence(timeout: 5))
        capture("07-video-detail")
        app.swipeUp()
        app.swipeUp()
        let files = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "用 Mac 离线生成")).firstMatch
        if files.exists {
            files.tap()
            app.swipeUp()
            XCTAssertTrue(app.buttons["guide.export"].waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["guide.import"].isEnabled)
            capture("13-local-model")
        }
        app.swipeDown()
        app.swipeDown()
        tap("detail.save")
        let before = app.buttons["detail.queue"].label
        tap("detail.queue")
        XCTAssertNotEqual(before, app.buttons["detail.queue"].label)
        tap("detail.queue")
        XCTAssertEqual(before, app.buttons["detail.queue"].label)
        tap("detail.later")
        XCTAssertTrue(app.buttons["detail.later"].label.contains("移出"))
        tap("detail.close")
        app.terminate()
        open(clean: false, options: ["-SimulateOffline"])
        XCTAssertTrue(app.buttons["sync.details"].label.contains("缓存"))
        capture("12-offline")
        tab("清单")
        app.segmentedControls.buttons["稍后"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 5))
        capture("09-later")
        tap("story.row")
        XCTAssertTrue(app.buttons["detail.later"].label.contains("移出"))
        tap("detail.read")
        XCTAssertTrue(app.buttons["detail.read"].label.contains("重新加入"))
        tap("detail.close")
        app.terminate()
        open(clean: false)
        tab("清单")
        app.segmentedControls.buttons["收藏"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 5))
        app.segmentedControls.buttons["已读"].tap()
        tap("story.row")
        XCTAssertTrue(app.buttons["detail.read"].label.contains("重新加入"), label)
        tap("detail.close")
        tab("发现")
        tap("sync.details")
        XCTAssertTrue(app.navigationBars["更新与缓存"].waitForExistence(timeout: 5))
        capture("08-status")
        tap("完成")
        tab("设置")
        tap("settings.preferences")
        app.swipeUp()
        let replan = app.buttons["replan.today"]
        XCTAssertTrue(replan.waitForExistence(timeout: 5))
        XCTAssertTrue(replan.isHittable)
        capture("14-replan")
        replan.tap()
        tap("重新精选")
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 2))
        app.navigationBars.buttons.firstMatch.tap()
        tab("清单")
        app.segmentedControls.buttons["已读"].tap()
        XCTAssertTrue(app.buttons["story.row"].firstMatch.waitForExistence(timeout: 5))
    }
}
