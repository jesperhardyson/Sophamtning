# Välj område igen: plan

> **För agenter:** Använd superpowers:subagent-driven-development eller superpowers:executing-plans för att genomföra planen uppgift för uppgift. Stegen har kryssrutor (`- [ ]`).

**Mål:** Kortet för ett ändrat område har en knapp som väljer om området och ersätter den sparade adressen, också i hushållet.

**Arkitektur:** Områdesmeddelanden (`omrade-…`) och nedlagda områden (`area.replacedBy`) blir egna kort, `AreaChangeCard`, som hör till en sparad adress. Logiken ligger i paketet och i `Android/core`. Knappen öppnar det befintliga adressflödet i områdesvalet, och valet går genom en ny `replaceArea` som bygger på `replace`.

**Teknik:** Swift 6, SwiftUI, Swift Testing/XCTest i `SophamtningKit`. Kotlin, Compose, JUnit i `Android/core`.

**Spec:** `docs/specs/2026-12-10-valj-omrade-igen.md`

## Globala krav

- Ett meddelande är ett områdesmeddelande när `id` börjar på `omrade-`. Dess id är `omrade-<ändringens id>-<område-id>`.
- Knappens text: "Välj område igen" (orter har flyttat) och "Välj nytt område" (nedlagt). Med fler än en sparad adress hos samma källa läggs " för {displayName}" till.
- Text för ett nedlagt område utan meddelande som gäller: "{label, annars street} läggs ner {SwedishFormat.dayMonth(retiredOn)}. Välj ditt nya område."
- Kortet för ett nedlagt område har inget kryss.
- Fälten `retiredOn` och `replacedBy` blir `nil` när de saknas, är `null` eller är trasiga. En tom lista blir `nil`.
- "I dag" är `StockholmClock.today(now:)`.
- All text och alla kommentarer på svenska. iOS-commits är `feat:`/`test:`. Android-commits är `build:`, men PR:en för Android får titeln `feat:` och släpper Android 1.0.0.

## Granskningsfokus

1. **Samma område valt igen.** `add` svarar `true` utan ny nyckel. Kortet ska stängas och inget annat ändras. Testas i uppgift 3.
2. **Två sparade adresser hos samma källa.** Varje kort hör till rätt adress, och knappen säger vilken. Testas i uppgift 2.
3. **Nedlagt område när meddelandet har slutat gälla.** Kortet visas ändå, med den egna texten. Testas i uppgift 2.
4. **Efterföljaren är redan sparad.** Ingen dubblett. Den gamla tas bort, och efterföljaren behåller sitt namn men får huvudadress och notisval. Testas i uppgift 3.
5. **Delad adress när delningen misslyckas.** Den gamla slutar bara delas när den nya har delats. Testas i uppgift 3.

---

## PR 1 (iOS): `feat: Välj område igen när källan ändrar områdena`

### Task 1: Avkodning av nedlagda områden

**Filer:**
- Ändra: `iOS/Packages/SophamtningKit/Sources/SophamtningKit/API/APIModels.swift`
- Test: `iOS/Packages/SophamtningKit/Tests/SophamtningKitTests/APIClientTests.swift`, fixturer i `Tests/SophamtningKitTests/Fixtures/`

**Gränssnitt:**
- Producerar:
  ```swift
  public struct AreaSuccessor: Codable, Hashable, Sendable { public let id: String; public let name: String; public let label: String?; public let day: String?; public let url: URL }
  // AreaDetails får:
  public let retiredOn: DayDate?
  public let replacedBy: [AreaSuccessor]?
  // AddressResponse får (från toppnivåns "area" i /adress):
  public let area: AreaDetails?
  ```
  `AreaDetails.init` och `AddressResponse.init` får parametrarna med standardvärdet `nil`, så att befintliga anrop inte ändras.

- [ ] **Steg 1: Fallerande tester:**
  - `adressMedNedlagtOmrade`: fixtur `adress-nedlagt.json` (kopia av ett områdessvar med `"area": {…, "retiredOn": "2028-01-01", "replacedBy": [två efterföljare, den andra med "label": null]}`) ger `area?.retiredOn == DayDate("2028-01-01")`, två efterföljare, `replacedBy?[1].label == nil`.
  - `adressUtanFalten`: en befintlig områdesfixtur utan fälten ger `area?.retiredOn == nil` och `area?.replacedBy == nil`, och `area?.day` är som i fixturen.
  - `trasigEfterfoljareTasBort`: en efterföljare utan `url` tas bort. Om ingen blir kvar är `replacedBy == nil`.
  - `trasigtRetiredOn`: `"retiredOn": "snart"` ger `nil`, och resten av svaret avkodas.
- [ ] **Steg 2:** `cd iOS/Packages/SophamtningKit && swift test --filter APIClientTests` → FAIL.
- [ ] **Steg 3:** Implementera med `Lenient<AreaSuccessor>` som för `messages`.
- [ ] **Steg 4:** Samma kommando → PASS.
- [ ] **Steg 5:** Commit `feat: Nedlagda områden avkodas från API:t`.

### Task 2: Korten för ändrade områden

**Filer:**
- Skapa: `iOS/Packages/SophamtningKit/Sources/SophamtningKit/Messages/AreaChanges.swift`
- Ändra: `iOS/Packages/SophamtningKit/Sources/SophamtningKit/App/AppModel+SourceMessages.swift`
- Test: `Tests/SophamtningKitTests/AreaChangesTests.swift`, `AppModelSourceMessagesTests.swift`

**Gränssnitt:**
- Konsumerar: uppgift 1.
- Producerar:
  ```swift
  public struct AreaChangeCard: Hashable, Sendable, Identifiable {
      public enum Kind: Hashable, Sendable { case moved, retired(on: DayDate, successors: [AreaSuccessor]) }
      public let address: AddressKey
      public let kind: Kind
      public let message: SourceMessage?   // nil bara för ett nedlagt område vars meddelande inte gäller
      public let title: String
      public let text: String
      public let buttonTitle: String
      public var closable: Bool            // sant bara för .moved
      public var id: String                // "\(address.source)/\(address.id)"
  }
  public enum AreaChanges {
      public static func isAreaMessage(_ message: SourceMessage) -> Bool
      public static func cards(addresses: [SavedAddress], responses: [AddressKey: AddressResponse], memory: SourceMessageMemory, today: DayDate) -> [AreaChangeCard]
      /// "omrade-2027-trakt-8" för trakt-8 → "omrade-2027-trakt-3" för trakt-3. nil när id:t inte slutar på det gamla områdets id.
      public static func messageId(_ id: String, movedFrom old: String, to new: String) -> String?
      public static func successorHits(for address: SavedAddress, successors: [AreaSuccessor]) -> [SearchHit]
  }
  // AppModel:
  public var visibleAreaChanges: [AreaChangeCard]
  ```
  `visibleSourceMessages` slutar visa områdesmeddelanden. `noteSourceMessages` ändras inte, så notiserna kommer som förut.

- [ ] **Steg 1: Fallerande tester** i `AreaChangesTests`:
  - `flyttadeOrter`: en adress med `omrade-2027-trakt-8` som gäller i dag ger ett kort `.moved`, meddelandets rubrik och text, `buttonTitle == "Välj område igen"`, `closable == true`.
  - `stangtKortVisasInte`: samma, med meddelandet stängt i minnet → inget kort.
  - `tvaAdresserHosSammaKalla`: två Avesta-adresser, "Stugan" med meddelandet → `buttonTitle == "Välj område igen för Stugan"`, och kortet hör till Stugans nyckel.
  - `nedlagtMedMeddelande`: `replacedBy` med två efterföljare och meddelandet gäller → `.retired`, meddelandets text, `buttonTitle == "Välj nytt område"`, `closable == false`.
  - `nedlagtUtanMeddelande`: `retiredOn` 2028-01-01, `label` "Område 4", inget meddelande → `text == "Område 4 läggs ner 1 januari. Välj ditt nya område."`.
  - `nedlagtStangtIMinnet`: meddelandet stängt i minnet → kortet visas ändå.
  - `vanligaMeddelandenGerInteKort`: `nya-trakter-2027` ger inget kort.
  - `messageIdForNyttOmrade`: `messageId("omrade-2027-trakt-8", movedFrom: "trakt-8", to: "trakt-3") == "omrade-2027-trakt-3"`, och `messageId("nya-trakter-2027", …) == nil`.
  - `efterfoljareSomTraffar`: `successorHits` ger `source`, `kommun` från adressen, `id`, `url`, `street == name`, `selection == "area"`, `detail == "Torsdag, jämn vecka · Område 4 norr"` och `detail == "Torsdag, jämn vecka"` när `label` är `nil`.
  - I `AppModelSourceMessagesTests`: `omradesmeddelandeVisasSomOmradeskort`: `visibleSourceMessages` saknar `omrade-…`, `visibleAreaChanges` har det, och i bakgrunden ges ändå en notis för det.
- [ ] **Steg 2:** `swift test --filter "AreaChangesTests|AppModelSourceMessagesTests"` → FAIL.
- [ ] **Steg 3:** Implementera. Datum med `SwedishFormat.dayMonth`. Ordningen på korten följer adresslistans ordning.
- [ ] **Steg 4:** Samma kommando → PASS.
- [ ] **Steg 5:** Commit `feat: Kort för ändrade områden`.

### Task 3: Byte och bekräftelse av område

**Filer:**
- Ändra: `iOS/Packages/SophamtningKit/Sources/SophamtningKit/App/AppModel.swift` (nära `replace`), `AppModel+SourceMessages.swift`
- Test: `Tests/SophamtningKitTests/AppModelTests.swift`, `AppModelHouseholdTests.swift`

**Gränssnitt:**
- Konsumerar: uppgift 2.
- Producerar:
  ```swift
  /// Samma område valt igen: kortet stängs.
  public func confirmArea(_ card: AreaChangeCard)
  /// Ett nytt område har sparats av adressflödet. `newWasSaved` säger om nyckeln fanns sparad innan flödet öppnades.
  @discardableResult
  public func replaceArea(_ card: AreaChangeCard, with new: AddressKey, newWasSaved: Bool) async -> Bool
  ```
  `replaceArea`: när `newWasSaved` är falskt, som `replace`. När den är sann tas den gamla bort, och den sparade får den gamlas `isPrimary` och `notificationsOn` men behåller `displayName`. Därefter markeras `messageId(card.message.id, movedFrom: old.id, to: new.id)` som sett och stängt, om det finns. Är den gamla delad i hushållet delas den nya (`setShared(true, for: new)`), och först när det har gått slutar den gamla delas.

- [ ] **Steg 1: Fallerande tester:**
  - `bekraftatOmradeStangerKortet`: `confirmArea` → kortet syns inte i `visibleAreaChanges`, adresserna är oförändrade.
  - `nyttOmradeErsatterAdressen`: "Hemma" (huvudadress, notiser på) på trakt-8 byts mot trakt-3 → en adress, trakt-3, namn "Hemma", huvudadress, notiser på.
  - `nyttOmradesMeddelandeStangsOchArSett`: efter bytet är `omrade-2027-trakt-3` stängt och sett, och när trakt-3:s svar med meddelandet har hämtats i bakgrunden kommer varken kort eller notis.
  - `efterfoljarenFannsRedan`: "Hemma" (trakt-4, huvudadress) och "Stugan" (trakt-4-norr) → bara trakt-4-norr, namn "Stugan", huvudadress.
  - I `AppModelHouseholdTests`: `delatOmradeDelasSomDetNya`: delad trakt-8 → efter bytet delas trakt-3 och trakt-8 inte längre. `delningMisslyckas`: när `share` kastar delas trakt-8 fortfarande, och adressen är ändå bytt lokalt.
- [ ] **Steg 2:** `swift test --filter "AppModelTests|AppModelHouseholdTests"` → FAIL.
- [ ] **Steg 3:** Implementera.
- [ ] **Steg 4:** Samma kommando → PASS, och sedan hela `swift test`.
- [ ] **Steg 5:** Commit `feat: Byte av område behåller namn, notiser och delning`.

### Task 4: Knappen på hemskärmen och flödet

**Filer:**
- Ändra: `iOS/Sophamtning/Views/HomeView.swift`, `iOS/Sophamtning/Views/FlowComponents.swift`
- Test: `iOS/SophamtningUITests/CoreFlowTests.swift`

**Gränssnitt:**
- Konsumerar: uppgift 2 och 3, `AddRoute.areas`, `AreaPickerView`, `model.api.areas(place:)`, `shortKommunName`.
- Producerar: `AddRoute.reselect(AddressKey)`. Den hämtar `areas(place: shortKommunName(address.kommun))` och visar `AreaPickerView` med `place` satt. Under hämtningen visas samma laddning som i kommunfrågan, och ett fel ger samma text som där, med Försök igen.

- [ ] **Steg 1:** `AreaChangeCard` på hemskärmen, efter källans meddelanden, med `MessageCard`: ikonen `map`, `link` = knappen, `onClose` bara när `closable`. VoiceOver läser knappen som en knapp.
- [ ] **Steg 2:** Knappen sparar kortet i `@State changing: AreaChangeCard?` och `knownKeys`, och öppnar `.add` med roten `.reselect(card.address)` för `.moved` och `.areas(title: "Välj nytt område", place: nil, hits: AreaChanges.successorHits(…), sources: [])` för `.retired`. `HomeSheet` får det fall som behövs för att bära roten.
- [ ] **Steg 3:** `onSaved`: finns en ny nyckel jämfört med `knownKeys`, `await model.replaceArea(card, with: ny, newWasSaved: false)`. Annars, om den valda träffens nyckel är kortets adress, `confirmArea(card)`, och annars `replaceArea(card, with: vald, newWasSaved: true)`. `AreaPickerView` behöver därför ge den valda träffens nyckel till `onSaved` (lägg till en parameter med standardvärde, så att andra anrop inte ändras).
- [ ] **Steg 4:** UI-test `testValjOmradeIgenErsatterOmradet` i `CoreFlowTests`, med en fixtur i UI-testernas fejkade API där Avestas Askön har `omrade-2027-…`: lägg till Askön, tryck "Välj område igen", välj ett annat område och spara → hemskärmen visar det nya området och inget områdeskort.
- [ ] **Steg 5:** Bygg appen och kör `-only-testing:SophamtningUITests/CoreFlowTests/testValjOmradeIgenErsatterOmradet` → PASS.
- [ ] **Steg 6:** Commit `feat: Knappen Välj område igen på hemskärmen`.

Därefter: hela UI-sviten en gång, en PR med titeln ovan, och ett testbygge till Jespers iPhone.

## PR 2 (Android): `feat: Välj område igen i Android-appen`

Samma beteende och samma tester, i Kotlin:

### Task 5: Avkodning och kort i `Android/core`

**Filer:** `Android/core/src/main/kotlin/se/hardyson/sophamtning/core/api/ApiModels.kt`, `ApiDecoding.kt`, ny `core/messages/AreaChanges.kt`, `core/app/AppModelSourceMessages.kt`, tester under `Android/core/src/test/`.

- [ ] Samma typer som uppgift 1–2 (`AreaSuccessor`, `AreaDetails.retiredOn/replacedBy`, `AreaChangeCard`, `AreaChanges.cards/messageId/successorHits`, `visibleAreaChanges`), med samma testfall och namn i camelCase. Fixturerna läses från `iOS/` och kopieras inte.
- [ ] `cd Android && ./gradlew :core:test` → PASS. Commit `build: Kort för ändrade områden i Android-kärnan`.

### Task 6: Byte och bekräftelse i `Android/core`

**Filer:** `core/app/AppModel.kt` (nära `replace`), hushållsdelen, tester.

- [ ] `confirmArea` och `replaceArea` med samma regler och testfall som uppgift 3.
- [ ] `./gradlew :core:test` → PASS. Commit `build: Byte av område i Android-kärnan`.

### Task 7: Knappen i Compose

**Filer:** `app/src/main/kotlin/se/hardyson/sophamtning/ui/home/HomeCards.kt`, `HomeScreen.kt`, `HomeViewModel.kt`, `ui/area/AreaScreens.kt`.

- [ ] Kortet med knappen, och områdesvalet öppnat för kommunen eller med efterföljarna, med samma `onSaved`-logik som uppgift 4.
- [ ] `./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug` → PASS. Commit `build: Knappen Välj område igen i Android-appen`.
