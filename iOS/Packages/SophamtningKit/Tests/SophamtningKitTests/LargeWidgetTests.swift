import Testing
import Foundation
import SophamtningKit

/// Fredag 6 november 2026 klockan 12:00 svensk tid.
private let now = StockholmClock.date(on: DayDate("2026-11-06")!, minutes: 12 * 60)

private let info: [String: FractionInfo] = [
    "rest": FractionInfo(name: "Restavfall", short: "Rest", color: "#474C48", icon: "trash-2"),
    "mat": FractionInfo(name: "Matavfall", short: "Mat", color: "#7A4A1E", icon: "apple"),
    "papper": FractionInfo(name: "Papper", short: "Papper", color: "#2E5E86", icon: "package"),
]

private func event(_ iso: String, _ fractions: [String], estimated: Bool = false) -> PickupEvent {
    PickupEvent(date: DayDate(iso)!, fractions: fractions, estimated: estimated, deviation: nil, warning: nil, labels: [:])
}

private func schedule(_ events: [PickupEvent], next: [NextPickup] = []) -> CachedSchedule {
    let response = AddressResponse(
        today: DayDate("2026-11-06")!,
        address: Address(id: "a", street: "Storgatan 12 B", locality: "Krylbo", kommun: "Avesta", source: "x", detail: nil, selection: "address", notice: nil),
        next: next, summary: "Gammal text", events: events, bins: [], fractions: info,
        links: Links(ics: URL(string: "https://example.com/a.ics")!, web: URL(string: "https://example.com/a")!),
        updatedAt: DayDate("2026-11-06")!
    )
    return CachedSchedule(response: response, fetchedAt: now, lastAttemptAt: now, lastError: nil)
}

private let home: SavedAddress = {
    var value = SavedAddress.fixture(key: AddressKey(source: "x", id: "home"), isPrimary: true)
    value.displayName = "Hemma"
    return value
}()

private func upcoming(_ events: [PickupEvent], at date: Date = now, limit: Int = 5) -> [UpcomingDay] {
    WidgetContent.upcoming(addresses: [home], schedule: schedule(events), now: date, limit: limit)
}

@Test func testKommandeEfterNastaTomning() {
    let days = upcoming([
        event("2026-11-09", ["rest", "mat"]),
        event("2026-11-12", ["papper"]),
        event("2026-11-16", ["rest", "mat"]),
    ])
    #expect(days.map(\.date) == [DayDate("2026-11-12")!, DayDate("2026-11-16")!])
    #expect(days.map(\.relative) == ["om 6 dagar", "om 10 dagar"])
    #expect(days.map(\.shortDate) == ["Tors 12 nov", "Mån 16 nov"])
    #expect(days[1].fractions.map(\.fraction) == ["mat", "rest"])
    #expect(days[1].fractions.map(\.daysUntil) == [10, 10])
}

@Test func testHogstLimitDatum() {
    let events = ["2026-11-09", "2026-11-12", "2026-11-16", "2026-11-19", "2026-11-23"].map { event($0, ["rest"]) }
    #expect(upcoming(events, limit: 2).map(\.date) == [DayDate("2026-11-12")!, DayDate("2026-11-16")!])
    #expect(upcoming(events, limit: 0).isEmpty)
}

@Test func testUppskattatDatumMarksCa() {
    let days = upcoming([event("2026-11-09", ["rest"]), event("2026-11-12", ["papper"], estimated: true)])
    #expect(days.count == 1)
    #expect(days[0].estimated)
    #expect(days[0].shortDate == "ca tors 12 nov")
    #expect(days[0].relative == "ca om 6 dagar")
    #expect(days[0].fractions.map(\.estimated) == [true])
}

@Test func testIngetKommandeGerTomLista() {
    #expect(upcoming([event("2026-11-09", ["rest"])]).isEmpty)
    #expect(upcoming([]).isEmpty)
    #expect(upcoming([event("2026-11-02", ["rest"])]).isEmpty)
    #expect(WidgetContent.upcoming(addresses: [home], schedule: nil, now: now, limit: 5).isEmpty)
    #expect(WidgetContent.upcoming(addresses: [], schedule: nil, now: now, limit: 5).isEmpty)
}

@Test func testIgnorerarSparadeDaysUntilOchText() {
    // Modellen har inga `daysUntil`/`text`-fält, så felet läggs i det som sparats: `next` (fel datum) och `summary` ("Gammal text").
    let wrong = [NextPickup(fraction: "papper", name: "Papper", color: "#2E5E86", date: DayDate("2026-11-30")!, estimated: false, warning: nil)]
    let cached = schedule([event("2026-11-09", ["rest"]), event("2026-11-12", ["papper"])], next: wrong)
    let days = WidgetContent.upcoming(addresses: [home], schedule: cached, now: now, limit: 5)
    #expect(days.map(\.relative) == ["om 6 dagar"])
    #expect(days[0].fractions.map(\.daysUntil) == [6])
}

@Test func testDagGransStockholm() {
    // 23:30 UTC den 6:e är 00:30 svensk tid den 7:e (normaltid), så i morgon är den 8:e.
    let lateUTC = Date(timeIntervalSince1970: DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 11, day: 6, hour: 23, minute: 30).date!.timeIntervalSince1970)
    let days = upcoming([event("2026-11-07", ["rest"]), event("2026-11-08", ["mat"]), event("2026-11-09", ["papper"])], at: lateUTC)
    #expect(days.map(\.date) == [DayDate("2026-11-08")!, DayDate("2026-11-09")!])
    #expect(days.map(\.relative) == ["i morgon", "i övermorgon"])
}

@Test func testUppskattatPerFraktionSammaDag() {
    // Två händelser samma dag, en uppskattad och en säker, samt en dubblett av "mat".
    let days = upcoming([
        event("2026-11-09", ["rest"]),
        event("2026-11-12", ["rest", "mat"]),
        event("2026-11-12", ["papper", "mat"], estimated: true),
    ])
    #expect(days.count == 1)
    #expect(days[0].estimated)
    #expect(days[0].shortDate == "ca tors 12 nov")
    #expect(days[0].fractions.map(\.fraction) == ["mat", "papper", "rest"])
    // "mat" finns i båda händelserna och räknas som uppskattad, "rest" är säker och "papper" uppskattad.
    #expect(days[0].fractions.map(\.estimated) == [true, true, false])
}

@Test func testDatumUtanFraktionerGerIngenRad() {
    // En händelse utan fraktioner ger ingen datumrad utan märken, som i adressvyn. Gränsen räknas efter de riktiga raderna.
    let days = upcoming([
        event("2026-11-09", ["rest"]),
        event("2026-11-12", []),
        event("2026-11-12", [], estimated: true),
        event("2026-11-16", ["mat"]),
        event("2026-11-19", []),
        event("2026-11-23", ["papper"]),
    ], limit: 2)
    #expect(days.map(\.date.iso) == ["2026-11-16", "2026-11-23"])
    #expect(days.allSatisfy { !$0.fractions.isEmpty })
}
