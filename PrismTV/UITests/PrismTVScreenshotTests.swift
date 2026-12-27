import XCTest

final class PrismTVScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureScreenshots() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()

        // 1. Live TV (Portrait)
        let liveHeading = app.staticTexts["Şu An Yayında"].firstMatch
        let liveChannel = app.staticTexts["TRT 1 4K"].firstMatch
        XCTAssertTrue(
            liveHeading.waitForExistence(timeout: 20) || liveChannel.waitForExistence(timeout: 5),
            "Live TV screen did not appear with mock data"
        )
        Thread.sleep(forTimeInterval: 1.0)
        try saveScreenshot(named: "01-live-portrait")

        // 2. Movies (Portrait)
        tapTab(in: app, identifier: "tab_movies", label: "Filmler")
        let heroPlayButton = app.buttons["movies_hero_play_button"].firstMatch
        XCTAssertTrue(
            heroPlayButton.waitForExistence(timeout: 15),
            "Movies screen did not load hero play button"
        )
        Thread.sleep(forTimeInterval: 1.0)
        try saveScreenshot(named: "02-movies-portrait")

        // 3. Series (Portrait)
        tapTab(in: app, identifier: "tab_series", label: "Diziler")
        let seriesTitle = app.staticTexts["Severance"].firstMatch
        XCTAssertTrue(
            seriesTitle.waitForExistence(timeout: 15),
            "Series screen did not load mock series"
        )
        Thread.sleep(forTimeInterval: 1.0)
        try saveScreenshot(named: "03-series-portrait")

        // 4. Player (Portrait)
        tapTab(in: app, identifier: "tab_movies", label: "Filmler")
        XCTAssertTrue(heroPlayButton.waitForExistence(timeout: 10))
        heroPlayButton.tap()

        let closePlayerButton = app.buttons["player_close_button"].firstMatch
        XCTAssertTrue(
            closePlayerButton.waitForExistence(timeout: 15),
            "Player overlay did not appear"
        )
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1.0)
        try saveScreenshot(named: "04-player-portrait")

        // 5. Player (Landscape)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        if !closePlayerButton.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.5)
        }
        try saveScreenshot(named: "05-player-landscape")

        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    private func tapTab(in app: XCUIApplication, identifier: String, label: String) {
        let candidates = [
            app.tabBars.buttons[label].firstMatch,
            app.buttons[identifier].firstMatch,
            app.buttons[label].firstMatch
        ]

        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            for candidate in candidates where candidate.exists && candidate.isHittable {
                candidate.tap()
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }

        for candidate in candidates where candidate.exists {
            candidate.tap()
            return
        }

        XCTFail("Could not find tab '\(label)' (\(identifier))")
    }

    @MainActor
    private func saveScreenshot(named name: String) throws {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)

        let outputDir: URL
        if let envPath = ProcessInfo.processInfo.environment["SCREENSHOT_OUTPUT_DIR"], !envPath.isEmpty {
            outputDir = URL(fileURLWithPath: envPath, isDirectory: true)
        } else {
            outputDir = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("build/screenshots", isDirectory: true)
        }

        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let fileURL = outputDir.appendingPathComponent("\(name).png")
        try screenshot.pngRepresentation.write(to: fileURL)
    }
}
