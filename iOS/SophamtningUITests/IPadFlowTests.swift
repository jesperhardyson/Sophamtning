import XCTest

/// Kärnflödet på iPad: en tillagd adress syns i sidopanelen och är vald i den stora vyn.
/// Testet hoppas över på iPhone, där hemskärmen har smal layout. Testdatat är detsamma som i `CoreFlowTests`.
@MainActor
final class IPadFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Bara på iPad")
        // Liggande: då står sidopanelen bredvid den stora vyn. Stående fälls den in över vyn, som i Väder.
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE"]
        app.launch()
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testLaggaTillAdressVisasISidopanelen() {
        let start = app.buttons["Gata och husnummer"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Hittar inte Gata och husnummer")
        start.tap()

        let field = app.textFields["Gata och husnummer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("testgatan 1")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "Sökningen ska ge träffar")
        hit.tap()

        // Sidopanelen: raden för adressen är vald.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Adressen ska synas i sidopanelen")
        XCTAssertTrue(row.isSelected, "Raden för adressen ska vara vald")
        XCTAssertFalse(app.staticTexts["När töms dina kärl?"].exists, "Det tomma läget ska vara borta")

        // Den stora vyn: namnet på den sparade adressen är titeln.
        XCTAssertTrue(app.navigationBars["Hemma"].waitForExistence(timeout: 5), "Den stora vyn ska visa den valda adressen")
    }

    /// Stående står sidopanelen över den stora vyn, som i Väder: den sveps fram från vänsterkanten, och ett tryck på den
    /// nedtonade vyn eller på en adress fäller in den igen.
    func testStaendeSidopanelSvepsFramOchFallsIn() {
        XCUIDevice.shared.orientation = .portrait
        let start = app.buttons["Gata och husnummer"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Hittar inte Gata och husnummer")
        start.tap()
        let field = app.textFields["Gata och husnummer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("testgatan 1")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "Sökningen ska ge träffar")
        hit.tap()
        XCTAssertTrue(app.navigationBars["Hemma"].waitForExistence(timeout: 10))

        // Sidopanelen syns när dess rubrik går att trycka på. Ett ögonblick för animationen före varje kontroll.
        let title = app.staticTexts["Sophämtning"]
        func sidebarShown() -> Bool {
            sleep(1)
            return title.exists && title.isHittable
        }
        XCTAssertFalse(sidebarShown(), "Stående ska sidopanelen vara infälld efter valet")

        // Svep från vänsterkanten.
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 1, dy: 0))
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 500, dy: 0)))
        XCTAssertTrue(sidebarShown(), "Ett svep från vänsterkanten ska visa sidopanelen")

        // Ett tryck på den nedtonade vyn fäller in den.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)).tap()
        XCTAssertFalse(sidebarShown(), "Ett tryck på den stora vyn ska fälla in sidopanelen")

        // Fram igen, och ett val av adressen fäller in den.
        edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 500, dy: 0)))
        XCTAssertTrue(sidebarShown())
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch.tap()
        XCTAssertFalse(sidebarShown(), "Ett val av adressen ska fälla in sidopanelen")
    }

    /// Vid rotation byter sidopanelen stil, och det delade fönstret byggs om. Den visade månaden, ett öppet Hela schemat
    /// och den valda adressen finns kvar efter vändningen.
    func testRotationBehallerManadOchHelaSchemat() {
        let start = app.buttons["Gata och husnummer"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Hittar inte Gata och husnummer")
        start.tap()
        let field = app.textFields["Gata och husnummer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("testgatan 1")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "Sökningen ska ge träffar")
        hit.tap()
        XCTAssertTrue(app.navigationBars["Hemma"].waitForExistence(timeout: 10))

        // Kalenderns rubrik, till exempel "December, 2026".
        let heading = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[A-ZÅÄÖ][a-zåäö]+, [0-9]{4}$")).firstMatch
        let next = app.buttons["Nästa månad"]
        scrollTo(next)
        let current = heading.label
        next.tap()
        let later = NSPredicate(format: "label != %@", current)
        expectation(for: later, evaluatedWith: heading)
        waitForExpectations(timeout: 5)
        let shown = heading.label

        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        scrollTo(heading)
        XCTAssertEqual(heading.label, shown, "Månaden ska finnas kvar efter vändningen")
        XCTAssertTrue(app.navigationBars["Hemma"].exists, "Den valda adressen ska finnas kvar")

        // Hela schemat står öppet över vändningen.
        let full = app.buttons["Hela schemat"]
        scrollTo(full)
        full.tap()
        XCTAssertTrue(app.navigationBars["Hela schemat"].waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertTrue(app.navigationBars["Hela schemat"].exists, "Hela schemat ska vara öppet efter vändningen")

        // Tillbaka till adressen, med samma månad.
        app.navigationBars["Hela schemat"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Hemma"].waitForExistence(timeout: 5))
        scrollTo(heading)
        XCTAssertEqual(heading.label, shown, "Månaden ska finnas kvar efter Hela schemat och vändningen")
    }

    /// Ett svep i sidled över kalendern bläddrar en månad åt det hållet.
    func testSvepISidledBladdrarManad() {
        let start = app.buttons["Gata och husnummer"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Hittar inte Gata och husnummer")
        start.tap()
        let field = app.textFields["Gata och husnummer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("testgatan 1")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "Sökningen ska ge träffar")
        hit.tap()
        XCTAssertTrue(app.navigationBars["Hemma"].waitForExistence(timeout: 10))

        let heading = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[A-ZÅÄÖ][a-zåäö]+, [0-9]{4}$")).firstMatch
        scrollTo(app.buttons["Nästa månad"])
        let first = heading.label
        // Mitt i rutnätet, en bit under rubriken.
        func swipe(_ dx: CGFloat) {
            let grid = heading.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 300, dy: 160))
            grid.press(forDuration: 0.05, thenDragTo: grid.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .fast, thenHoldForDuration: 0)
            sleep(1)
        }
        swipe(-300)
        XCTAssertNotEqual(heading.label, first, "Ett svep åt vänster ska visa nästa månad")
        swipe(300)
        XCTAssertEqual(heading.label, first, "Ett svep åt höger ska visa föregående månad")
    }

    /// Scrollar den stora vyn tills elementet går att trycka på.
    private func scrollTo(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Hittar inte \(element)")
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        for _ in 0..<6 where !element.isHittable { app.swipeDown() }
    }
}
