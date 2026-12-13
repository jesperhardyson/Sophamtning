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
}
