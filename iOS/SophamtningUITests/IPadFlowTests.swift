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
}
