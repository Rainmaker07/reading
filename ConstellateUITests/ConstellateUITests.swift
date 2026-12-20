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
        XCTAssertTrue(element(containing: "CURRENTLY READING", in: app).waitForExistence(timeout: 5),
                      "Currently reading card is missing")
        snapshot(app, "01-Library")

        let book = app.buttons["book-The Night Circus"].firstMatch
        if book.waitForExistence(timeout: 5) {
            book.tap()
        } else {
            element(containing: "The Night Circus", in: app).tap()
        }
        XCTAssertTrue(app.staticTexts["Connected books"].waitForExistence(timeout: 5), "Book page did not open")
        XCTAssertTrue(element(containing: "The Starless Sea", in: app).waitForExistence(timeout: 5),
                      "Expected The Starless Sea among connected books")
        snapshot(app, "02-Book")

        app.swipeUp()
        snapshot(app, "03-Book-connections")

        openTab("Discover", in: app)
        XCTAssertTrue(app.navigationBars["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "All Systems Red", in: app).waitForExistence(timeout: 5),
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

        openTab("Library", in: app)
        let iconButton = app.buttons["app-icon-button"]
        if !iconButton.waitForExistence(timeout: 3) {
            // The Library tab still shows the book page; tapping the tab again returns to the top.
            openTab("Library", in: app)
        }
        XCTAssertTrue(iconButton.waitForExistence(timeout: 5), "App icon button is missing")
        iconButton.tap()
        XCTAssertTrue(app.navigationBars["App icon"].waitForExistence(timeout: 5), "App icon picker did not open")
        XCTAssertTrue(element(containing: "Lamplight", in: app).waitForExistence(timeout: 5), "Expected the Lamplight icon")
        snapshot(app, "08-AppIcons")
        app.buttons["Done"].firstMatch.tap()

        let fillButton = app.buttons["fill-in-tags-button"]
        XCTAssertTrue(fillButton.waitForExistence(timeout: 5), "Fill in tags button is missing")
        fillButton.tap()
        XCTAssertTrue(app.buttons["suggest-all-button"].waitForExistence(timeout: 5), "Suggest for all button is missing")
        XCTAssertTrue(element(containing: "Hardcover", in: app).waitForExistence(timeout: 5), "Hardcover card is missing")
        snapshot(app, "10-FillInTags")
        app.buttons["Done"].firstMatch.tap()

        let reading = app.buttons["current-Piranesi"].firstMatch
        if reading.waitForExistence(timeout: 5) {
            reading.tap()
        } else {
            element(containing: "Piranesi", in: app).tap()
        }
        let suggest = app.buttons["suggest-tags-button"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 5), "Suggest button is missing")
        suggest.tap()
        // The sample description mentions "memory", which Piranesi isn't tagged with yet.
        XCTAssertTrue(element(containing: "Mentions “memory”", in: app).waitForExistence(timeout: 10),
                      "Expected a suggestion with its reason")
        snapshot(app, "09-Suggestions")
    }

    @MainActor
    private func openTab(_ name: String, in app: XCUIApplication) {
        var tabButton = app.tabBars.buttons[name].firstMatch
        if !tabButton.waitForExistence(timeout: 2) || !tabButton.isHittable {
            // The Liquid Glass tab bar shrinks while scrolling down; scrolling back up restores it.
            app.swipeDown()
            app.swipeDown()
            tabButton = app.tabBars.buttons[name].firstMatch
        }
        if tabButton.waitForExistence(timeout: 3) {
            tabButton.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    /// Text inside a tappable card is merged into the card's label, so match on contained text.
    @MainActor
    private func element(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text))
            .firstMatch
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
