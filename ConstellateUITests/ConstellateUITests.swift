import XCTest

/// Walks through the main screens with the sample library and saves a screenshot of each.
final class ConstellateUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTourOfTheApp() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestSampleData"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 15), "Library screen did not appear")
        XCTAssertTrue(app.staticTexts["CURRENTLY READING"].waitForExistence(timeout: 5))
        snapshot(app, "01-Library")

        let book = app.buttons["book-The Night Circus"].firstMatch
        if book.waitForExistence(timeout: 5) {
            book.tap()
        } else {
            app.staticTexts["The Night Circus"].firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["Connected books"].waitForExistence(timeout: 5), "Book page did not open")
        XCTAssertTrue(app.staticTexts["Piranesi"].exists || app.staticTexts["The Starless Sea"].exists,
                      "Expected a connected book")
        snapshot(app, "02-Book")

        app.swipeUp()
        snapshot(app, "03-Book-connections")

        openTab("Discover", in: app)
        XCTAssertTrue(app.navigationBars["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["All Systems Red"].waitForExistence(timeout: 5),
                      "Discover should suggest All Systems Red for a Project Hail Mary fan")
        snapshot(app, "04-Discover")

        openTab("Map", in: app)
        XCTAssertTrue(app.navigationBars["Taste map"].waitForExistence(timeout: 5))
        snapshot(app, "05-Map")

        openTab("Stats", in: app)
        XCTAssertTrue(app.navigationBars["Stats"].waitForExistence(timeout: 5))
        snapshot(app, "06-Stats")

        openTab("Search", in: app)
        XCTAssertTrue(app.navigationBars["Find books"].waitForExistence(timeout: 5))
        snapshot(app, "07-Search")
    }

    @MainActor
    private func openTab(_ name: String, in app: XCUIApplication) {
        let tabButton = app.tabBars.buttons[name].firstMatch
        if tabButton.waitForExistence(timeout: 3) {
            tabButton.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
