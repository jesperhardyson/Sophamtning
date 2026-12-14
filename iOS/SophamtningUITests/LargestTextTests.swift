import XCTest

/// Största textstorleken: hem, adressvyn och hela schemat ryms i skärmens bredd. Rubriken står kvar vid marginalen,
/// och inget element går utanför höger kant. Kärlkorten ligger i en ScrollView i sidled och får gå utanför.
/// På iPad (stående) är hem sidopanelen, som fälls ut bredvid den stora vyn. Adressvyn är den stora vyn, utan något att gå
/// tillbaka från.
@MainActor
final class LargestTextTests: XCTestCase {
    private var app: XCUIApplication!
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad
    /// Rubriken över kärlen i adressvyn. På iPad står kärlen i den stora vyn under rubriken Kärlen.
    private var binsTitle: String { isPad ? "Kärlen" : "Per kärl" }

    override func setUp() async throws {
        continueAfterFailure = true
        if isPad { XCUIDevice.shared.orientation = .portrait }
        app = XCUIApplication()
        app.launchArguments = [
            "-uitest", "-AppleLanguages", "(sv)", "-AppleLocale", "sv_SE",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
    }

    func testStorstaTextenRymsIBredden() {
        // Hem, tomt läge och med en adress.
        let home = app.staticTexts["När töms dina kärl?"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        checkFits("hem-tom", title: home)
        addAddress()
        if isPad { showSidebar() }
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), isPad ? "Sidopanelen ska visa adressen" : "Huvudkortet ska visa adressen")
        // På iPad är raden i sidopanelen hemskärmens rubrik. Sidopanelen står med en smal marginal från fönstrets kant.
        if isPad {
            checkFits("hem", title: card, margin: 8)
        } else {
            checkFits("hem", title: app.staticTexts["hem-rubrik"])
        }

        // Adressvyn.
        openAddress(card, offset: 400)
        XCTAssertTrue(app.staticTexts[binsTitle].waitForExistence(timeout: 10))
        // Rubriken "Hemma" står i systemets fält. Adressen och platsen under den börjar vid marginalen.
        let lines = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Testgatan 1, Uppsala")).firstMatch
        // Sidor med systemets stora rubrik har systemets marginal, så att innehållet har samma kant som rubriken.
        checkFits("adress", title: lines, margin: 16)

        // Hela schemat.
        let link = app.buttons["Hela schemat"]
        for _ in 0..<8 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.isHittable, "Länken till hela schemat ska finnas")
        link.tap()
        let row = app.otherElements.matching(NSPredicate(format: "label CONTAINS %@", "Plastförpackningar")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Hela schemat ska visa raderna")
        checkFits("hela-schemat", title: row, margin: 16)
    }

    /// Hushållet: kortet med Ställ ut kärlen och bocken, reglaget i adressvyn och arket med deltagare.
    func testStorstaTextenHushall() {
        app.terminate()
        app.launchArguments += ["-uitest-hushall"]
        app.launch()

        let placeOut = app.buttons["Ställ ut kärlen"]
        XCTAssertTrue(placeOut.waitForExistence(timeout: 10), "Kortet ska ha knappen Ställ ut kärlen")
        for _ in 0..<8 where !placeOut.isHittable { app.swipeUp() }
        checkFits("hushall-hem", title: placeOut)
        placeOut.tap()
        let undo = app.buttons["Ångra"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        for _ in 0..<8 where !undo.isHittable { app.swipeUp() }
        let mark = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Utställt av dig, kl.")).firstMatch
        checkFits("hushall-utstallt", title: mark)

        // Adressvyn, med reglaget Dela med hushållet.
        app.swipeDown()
        app.swipeDown()
        if isPad { showSidebar() }
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        openAddress(card, offset: 200)
        XCTAssertTrue(app.staticTexts[binsTitle].waitForExistence(timeout: 10))
        let share = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Dela med hushållet")).firstMatch
        for _ in 0..<12 where !(share.exists && share.isHittable) { app.swipeUp() }
        XCTAssertTrue(share.isHittable, "Reglaget Dela med hushållet ska finnas")
        checkFits("hushall-adress", title: share, margin: 16)
        if !isPad { app.buttons["BackButton"].firstMatch.tap() }

        // Arket Hushåll: på iPhone från raden i inställningarna, på iPad med knappen Hushåll i sidopanelen.
        if isPad {
            showSidebar()
            let household = app.buttons["Hushåll"]
            XCTAssertTrue(household.waitForExistence(timeout: 10))
            household.tap()
        } else {
            let settings = app.buttons["Inställningar"]
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Hushåll")).firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
        }
        let kim = app.staticTexts["Kim"]
        XCTAssertTrue(kim.waitForExistence(timeout: 10), "Arket ska visa deltagarna")
        checkFits("hushall-ark", title: kim, margin: 16)
        app.swipeUp()
        checkFits("hushall-ark-nedre", title: app.buttons["Lämna hushållet"], margin: 16)
    }

    // MARK: Hjälpare

    /// Fäller ut sidopanelen på iPad med systemets knapp i den stora vyns fält. Knappen heter "Sidofält" eller
    /// "Visa sidofältet" beroende på iOS-version.
    private func showSidebar(file: StaticString = #filePath, line: UInt = #line) {
        let toggle = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidofält")).firstMatch
        guard toggle.waitForExistence(timeout: 10) else {
            return XCTFail("Hittar inte knappen för sidopanelen: \(app.buttons.debugDescription)", file: file, line: line)
        }
        toggle.tap()
        // Den stora vyn blir smalare medan sidopanelen kommer in. Texten granskas först när den har landat.
        sleep(2)
    }

    /// Öppnar adressvyn från kortet. På iPhone är kortet högre än skärmen, så trycket görs `offset` punkter under dess
    /// överkant, när arket har stängts. På iPad väljer raden i sidopanelen adressen.
    private func openAddress(_ card: XCUIElement, offset: CGFloat) {
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: card)
        wait(for: [hittable], timeout: 10)
        if isPad {
            card.tap()
        } else {
            card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.frame.width / 2, dy: offset)).tap()
        }
    }

    /// Rubriken börjar vid marginalen, och inget element slutar till höger om fönstret.
    private func checkFits(_ screen: String, title: XCUIElement, margin: CGFloat = 24, file: StaticString = #filePath, line: UInt = #line) {
        let width = app.windows.firstMatch.frame.width
        XCTAssertGreaterThanOrEqual(title.frame.minX, margin - 0.5, "\(screen): rubriken ska börja vid marginalen", file: file, line: line)
        guard let root = try? app.snapshot() else { return XCTFail("\(screen): ingen ögonblicksbild", file: file, line: line) }
        // Systemets toning under navigeringsfältet i iOS 26 är bredare än fönstret, men är inget av appens element. Detsamma
        // gäller toningen bakom ett ark över ett annat ark: en tom vy utan etikett som går utanför fönstret åt alla håll.
        for element in flatten(root) where element.frame.maxX > width + 0.5 && !element.frame.isEmpty
            && element.identifier != "AdditionalDimmingOverlay" && !isSheetDimming(element) {
            XCTFail("\(screen): \(element.elementType.rawValue) '\(element.label)' slutar vid \(element.frame.maxX), fönstret är \(width) brett", file: file, line: line)
        }
    }

    private func isSheetDimming(_ element: XCUIElementSnapshot) -> Bool {
        guard element.elementType == .other, element.children.isEmpty else { return false }
        // På iPad ligger systemets yta "avfärda popup" bakom ett formulärblad. Den är dubbelt så bred som fönstret och
        // stänger arket vid ett tryck utanför det.
        if element.label == "avfärda popup" { return true }
        return element.label.isEmpty && element.frame.minX < 0 && element.frame.minY < 0
    }

    private func flatten(_ element: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        [element] + element.children.flatMap { flatten($0) }
    }

    /// Söker och sparar Testgatan 1 från det tomma hemläget.
    private func addAddress() {
        let open = app.buttons["Gata och husnummer"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let field = app.textFields["Gata och husnummer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("testgatan 1")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Testgatan 1")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "Sökningen ska ge träffar")
        hit.tap()
    }
}
