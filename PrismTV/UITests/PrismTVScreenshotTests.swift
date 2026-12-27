import UIKit
import XCTest

final class PrismTVScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureScreenshots() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()

        // 1. Live TV (Portrait & Landscape)
        let liveHeading = app.staticTexts["Şu An Yayında"].firstMatch
        let liveChannel = app.staticTexts["TRT 1 4K"].firstMatch
        XCTAssertTrue(
            liveHeading.waitForExistence(timeout: 20) || liveChannel.waitForExistence(timeout: 5),
            "Live TV screen did not appear with mock data"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "01-live-portrait",
            landscapeName: "02-live-landscape"
        )

        // 2. TV Guide / EPGGuideView (Portrait & Landscape)
        let epgButton = app.buttons["live_epg_guide_button"].firstMatch
        XCTAssertTrue(epgButton.waitForExistence(timeout: 10), "TV Rehberi button not found")
        epgButton.tap()
        let epgCloseButton = app.buttons["epg_close_button"].firstMatch
        XCTAssertTrue(epgCloseButton.waitForExistence(timeout: 10), "EPGGuideView did not appear")
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "03-epg-portrait",
            landscapeName: "04-epg-landscape"
        )
        epgCloseButton.tap()
        XCTAssertTrue(epgButton.waitForExistence(timeout: 10), "Did not return to Live TV from EPG")

        // 3. Movies (Portrait & Landscape)
        tapTab(in: app, identifier: "tab_movies", labels: ["Filmler"])
        let heroPlayButton = app.buttons["movies_hero_play_button"].firstMatch
        XCTAssertTrue(
            heroPlayButton.waitForExistence(timeout: 15),
            "Movies screen did not load hero play button"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "05-movies-portrait",
            landscapeName: "06-movies-landscape"
        )

        // 4. Movie Detail (Portrait & Landscape)
        let heroDetailButton = app.buttons["movies_hero_detail_button"].firstMatch
        XCTAssertTrue(heroDetailButton.waitForExistence(timeout: 10), "Hero movie detail button not found")
        heroDetailButton.tap()
        let movieBackButton = app.buttons["movie_detail_back_button"].firstMatch
        XCTAssertTrue(movieBackButton.waitForExistence(timeout: 10), "MovieDetailView did not appear")
        Thread.sleep(forTimeInterval: 0.6)
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "07-movie-detail-portrait",
            landscapeName: "08-movie-detail-landscape"
        )
        movieBackButton.tap()
        if !heroPlayButton.waitForExistence(timeout: 15) {
            if movieBackButton.exists {
                movieBackButton.tap()
            } else {
                tapTab(in: app, identifier: "tab_movies", labels: ["Filmler"])
            }
            assertExists(heroPlayButton, timeout: 10, message: "Did not return to Movies from detail", in: app)
        }

        // 5. Series (Portrait & Landscape)
        tapTab(in: app, identifier: "tab_series", labels: ["Diziler"])
        let seriesTitle = app.staticTexts["Severance"].firstMatch
        XCTAssertTrue(
            seriesTitle.waitForExistence(timeout: 15),
            "Series screen did not load mock series"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "09-series-portrait",
            landscapeName: "10-series-landscape"
        )

        // 6. Series Detail (Portrait & Landscape)
        let seriesInfoButton = app.buttons["series_hero_info_button"].firstMatch
        let seriesHeroButton = app.buttons["series_hero_cta_button"].firstMatch
        if seriesInfoButton.waitForExistence(timeout: 10) {
            seriesInfoButton.tap()
        } else {
            XCTAssertTrue(seriesHeroButton.waitForExistence(timeout: 5), "Series hero CTA button not found")
            seriesHeroButton.tap()
        }
        let seriesBackButton = app.buttons["series_detail_back_button"].firstMatch
        XCTAssertTrue(seriesBackButton.waitForExistence(timeout: 10), "SeriesDetailView did not appear")
        Thread.sleep(forTimeInterval: 0.6)
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "11-series-detail-portrait",
            landscapeName: "12-series-detail-landscape"
        )
        seriesBackButton.tap()
        if !seriesTitle.waitForExistence(timeout: 15) {
            if seriesBackButton.exists {
                seriesBackButton.tap()
            } else {
                tapTab(in: app, identifier: "tab_series", labels: ["Diziler"])
            }
            assertExists(seriesTitle, timeout: 10, message: "Did not return to Series from detail", in: app)
        }

        // 7. Archive (Portrait & Landscape with mock downloads)
        tapTab(in: app, identifier: "tab_archive", labels: ["Arşiv"])
        let archiveManageButton = app.buttons["Yönet"].firstMatch
        let archiveMovie = app.staticTexts["Dune: Çöl Gezegeni Bölüm İki"].firstMatch
        XCTAssertTrue(
            archiveManageButton.waitForExistence(timeout: 10) || archiveMovie.waitForExistence(timeout: 5),
            "ArchiveView did not load mock downloads"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "13-archive-portrait",
            landscapeName: "14-archive-landscape"
        )

        // 8. Search (Portrait & Landscape with mock query results)
        tapTab(in: app, identifier: "tab_search", labels: ["Ara", "Search", "magnifyingglass"])
        let searchField = app.textFields["search_query_field"].firstMatch
        assertExists(searchField, timeout: 10, message: "Search field not found", in: app)
        searchField.tap()
        searchField.typeText("Dune\n")
        let searchResult = app.staticTexts["Dune: Çöl Gezegeni Bölüm İki"].firstMatch
        assertExists(searchResult, timeout: 10, message: "Search results did not appear", in: app)
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "15-search-portrait",
            landscapeName: "16-search-landscape"
        )

        // 9. Settings (Portrait & Landscape)
        tapTab(in: app, identifier: "tab_live", labels: ["Canlı"])
        let settingsButton = app.buttons["top_settings_button"].firstMatch
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10), "Settings button not found")
        settingsButton.tap()
        let settingsBackButton = app.buttons["settings_back_button"].firstMatch
        XCTAssertTrue(settingsBackButton.waitForExistence(timeout: 10), "SettingsView did not appear")
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "17-settings-portrait",
            landscapeName: "18-settings-landscape"
        )
        settingsBackButton.tap()
        if !settingsButton.waitForExistence(timeout: 15) {
            if settingsBackButton.exists {
                settingsBackButton.tap()
            } else {
                tapTab(in: app, identifier: "tab_live", labels: ["Canlı"])
            }
            assertExists(settingsButton, timeout: 10, message: "Did not return to Live TV from Settings", in: app)
        }

        // 10. VOD Player (Portrait & Landscape)
        tapTab(in: app, identifier: "tab_movies", labels: ["Filmler"])
        XCTAssertTrue(heroPlayButton.waitForExistence(timeout: 10))
        heroPlayButton.tap()
        let closePlayerButton = app.buttons["player_close_button"].firstMatch
        XCTAssertTrue(
            closePlayerButton.waitForExistence(timeout: 15),
            "VOD Player overlay did not appear"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "19-vod-player-portrait",
            landscapeName: "20-vod-player-landscape",
            ensureOverlayElement: closePlayerButton
        )
        if !closePlayerButton.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = closePlayerButton.waitForExistence(timeout: 3)
        }
        closePlayerButton.tap()
        XCTAssertTrue(heroPlayButton.waitForExistence(timeout: 10), "Did not close VOD player")

        // 11. Live Player with EPG bottom dock (Portrait & Landscape)
        tapTab(in: app, identifier: "tab_live", labels: ["Canlı"])
        let liveCard = app.buttons["live_channel_card_mock-live-trt1"].firstMatch
        XCTAssertTrue(liveCard.waitForExistence(timeout: 10), "Mock live channel card not found")
        liveCard.tap()
        XCTAssertTrue(
            closePlayerButton.waitForExistence(timeout: 15),
            "Live Player overlay did not appear"
        )
        try capturePortraitAndLandscape(
            in: app,
            portraitName: "21-live-player-portrait",
            landscapeName: "22-live-player-landscape",
            ensureOverlayElement: closePlayerButton
        )
        if !closePlayerButton.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = closePlayerButton.waitForExistence(timeout: 3)
        }
        closePlayerButton.tap()
    }

    @MainActor
    private func capturePortraitAndLandscape(
        in app: XCUIApplication,
        portraitName: String,
        landscapeName: String,
        ensureOverlayElement: XCUIElement? = nil
    ) throws {
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.9)
        if let overlayElement = ensureOverlayElement, !overlayElement.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = overlayElement.waitForExistence(timeout: 3)
        }
        try saveScreenshot(named: portraitName, isLandscape: false)

        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.3)
        if let overlayElement = ensureOverlayElement, !overlayElement.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = overlayElement.waitForExistence(timeout: 3)
        }
        try saveScreenshot(named: landscapeName, isLandscape: true)

        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.7)
    }

    @MainActor
    private func assertExists(
        _ element: XCUIElement,
        timeout: TimeInterval,
        message: String,
        in app: XCUIApplication
    ) {
        if !element.waitForExistence(timeout: timeout) {
            print("UI_TEST_DEBUG_HIERARCHY:\n\(app.debugDescription)")
            XCTFail(message)
        }
    }

    @MainActor
    private func tapTab(in app: XCUIApplication, identifier: String, labels: [String]) {
        var candidates: [XCUIElement] = [app.buttons[identifier].firstMatch]
        for label in labels {
            candidates.append(app.tabBars.buttons[label].firstMatch)
            candidates.append(app.buttons[label].firstMatch)
        }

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

        XCTFail("Could not find tab '\(labels.joined(separator: "/"))' (\(identifier))")
    }

    @MainActor
    private func saveScreenshot(named name: String, isLandscape: Bool) throws {
        let screenshot = XCUIScreen.main.screenshot()
        let rawImage = screenshot.image

        let format = UIGraphicsImageRendererFormat()
        format.scale = rawImage.scale
        format.opaque = true

        var normalizedImage = rawImage
        if rawImage.imageOrientation != .up {
            let uprightRenderer = UIGraphicsImageRenderer(size: rawImage.size, format: format)
            normalizedImage = uprightRenderer.image { _ in
                rawImage.draw(in: CGRect(origin: .zero, size: rawImage.size))
            }
        }

        if isLandscape && normalizedImage.size.height > normalizedImage.size.width {
            let targetSize = CGSize(width: normalizedImage.size.height, height: normalizedImage.size.width)
            let rotatedRenderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            let sourceImage = normalizedImage
            normalizedImage = rotatedRenderer.image { ctx in
                ctx.cgContext.translateBy(x: 0, y: sourceImage.size.width)
                ctx.cgContext.rotate(by: -CGFloat.pi / 2)
                sourceImage.draw(at: .zero)
            }
        }

        let pngData = normalizedImage.pngData() ?? screenshot.pngRepresentation
        let attachment = XCTAttachment(data: pngData, uniformTypeIdentifier: "public.png")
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
        try pngData.write(to: fileURL)
    }
}
