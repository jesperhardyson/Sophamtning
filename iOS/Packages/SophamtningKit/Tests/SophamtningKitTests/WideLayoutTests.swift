import Testing
import Foundation
import SophamtningKit

private func address(_ id: String, name: String = "Adress", primary: Bool = false) -> SavedAddress {
    SavedAddress(key: AddressKey(source: "uppsala", id: id), url: URL(string: "https://sopor.hardyson.se/api/v1/\(id)")!, street: "Storgatan 2", locality: "Uppsala", kommun: "Uppsala kommun", detail: nil, selection: "address", displayName: name, isPrimary: primary, addedAt: Date(timeIntervalSince1970: 0))
}

private func key(_ id: String) -> AddressKey { AddressKey(source: "uppsala", id: id) }

private func noon(_ iso: String) -> Date { StockholmClock.date(on: DayDate(iso)!, minutes: 12 * 60) }

private func event(_ iso: String, _ fractions: [String], estimated: Bool = false) -> PickupEvent {
    PickupEvent(date: DayDate(iso)!, fractions: fractions, estimated: estimated, deviation: nil, warning: nil, labels: [:])
}

private func schedule(_ events: [PickupEvent]) throws -> CachedSchedule {
    let url = try #require(Bundle.module.url(forResource: "adress", withExtension: "json", subdirectory: "Fixtures"))
    let base = try JSONDecoder().decode(AddressResponse.self, from: Data(contentsOf: url))
    let response = AddressResponse(today: base.today, address: base.address, next: [], summary: "", events: events, bins: [], fractions: base.fractions, links: base.links, updatedAt: base.updatedAt)
    return CachedSchedule(response: response, fetchedAt: noon("2026-11-06"), lastAttemptAt: noon("2026-11-06"), lastError: nil)
}

private func days(_ month: WideLayout.CalendarMonth) -> [WideLayout.CalendarDay] { month.weeks.flatMap { $0 } }

@Test func testInitialSelectionArHuvudadressen() {
    let list = [address("a"), address("b", primary: true), address("c")]
    #expect(WideLayout.initialSelection(addresses: list) == key("b"))
    #expect(WideLayout.initialSelection(addresses: [address("a"), address("c")]) == key("a"))
}

@Test func testInitialSelectionUtanAdresserArNil() {
    #expect(WideLayout.initialSelection(addresses: []) == nil)
    #expect(WideLayout.validSelection(key("a"), addresses: []) == nil)
}

@Test func testValdAdressSomTasBortGarTillHuvudadressen() {
    let list = [address("a"), address("b", primary: true)]
    #expect(WideLayout.validSelection(key("gone"), addresses: list) == key("b"))
    #expect(WideLayout.validSelection(nil, addresses: list) == key("b"))
}

@Test func testValdAdressBehallsNarHuvudadressenByts() {
    let before = [address("a", primary: true), address("b")]
    let after = [address("a"), address("b", primary: true)]
    #expect(WideLayout.validSelection(key("a"), addresses: before) == key("a"))
    #expect(WideLayout.validSelection(key("a"), addresses: after) == key("a"))
}

@Test func testKortForValdAdressHarIngetNamn() {
    let list = [address("a", name: "Hemma", primary: true), address("b", name: "Stugan")]
    #expect(WideLayout.cardAddressName(for: key("a"), selected: key("a"), addresses: list) == nil)
}

@Test func testKortForAnnanAdressNamnerDen() {
    let list = [address("a", name: "Hemma", primary: true), address("b", name: "Stugan")]
    #expect(WideLayout.cardAddressName(for: key("b"), selected: key("a"), addresses: list) == "Stugan")
    #expect(WideLayout.cardAddressName(for: key("b"), selected: nil, addresses: list) == "Stugan")
}

@Test func testKalenderBorjarPaMandagIVeckan() {
    let month = WideLayout.calendar(schedule: nil, now: noon("2026-11-06"), weeks: 5)
    #expect(month.weeks.count == 5)
    #expect(month.weeks.allSatisfy { $0.count == 7 })
    #expect(month.weeks[0][0].date == DayDate("2026-11-02"))
    #expect(month.weeks[0][6].date == DayDate("2026-11-08"))
    #expect(month.weeks[4][6].date == DayDate("2026-12-06"))
    #expect(month.title == "NOVEMBER")
    // En söndag hör till veckan som slutar på den.
    #expect(WideLayout.calendar(schedule: nil, now: noon("2026-11-08"), weeks: 1).weeks[0][0].date == DayDate("2026-11-02"))
    #expect(WideLayout.calendar(schedule: nil, now: noon("2026-11-09"), weeks: 1).weeks[0][0].date == DayDate("2026-11-09"))
}

@Test func testKalenderIdagOchPasserat() {
    let all = days(WideLayout.calendar(schedule: nil, now: noon("2026-11-06"), weeks: 2))
    #expect(all.filter(\.isToday).map(\.date) == [DayDate("2026-11-06")!])
    #expect(all.filter(\.isPast).map(\.date.iso) == ["2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05"])
    #expect(all.first(where: \.isToday)?.isPast == false)
}

@Test func testKalenderManadsbyteGerKortNamn() {
    let all = days(WideLayout.calendar(schedule: nil, now: noon("2026-11-06"), weeks: 5))
    #expect(all.first(where: { $0.date == DayDate("2026-12-01") })?.label == "1 dec")
    #expect(all.first(where: { $0.date == DayDate("2026-11-30") })?.label == "30")
    #expect(all.first(where: { $0.date == DayDate("2026-11-02") })?.label == "2")
}

@Test func testKalenderHamtningarPaRattDag() throws {
    let s = try schedule([event("2026-11-09", ["rest"]), event("2026-11-09", ["mat", "rest"]), event("2026-11-12", ["papper"])])
    let all = days(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 2))
    #expect(all.first(where: { $0.date == DayDate("2026-11-09") })?.fractions.map(\.id) == ["rest", "mat"])
    #expect(all.first(where: { $0.date == DayDate("2026-11-12") })?.fractions.map(\.id) == ["papper"])
    #expect(all.filter { !$0.fractions.isEmpty }.count == 2)
    #expect(all.first(where: { $0.date == DayDate("2026-11-10") })?.fractions.isEmpty == true)
}

@Test func testKalenderUppskattatDatum() throws {
    let s = try schedule([event("2026-11-10", ["rest"], estimated: true), event("2026-11-11", ["mat"])])
    let all = days(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 2))
    #expect(all.first(where: { $0.date == DayDate("2026-11-10") })?.estimated == true)
    #expect(all.first(where: { $0.date == DayDate("2026-11-11") })?.estimated == false)
    #expect(all.first(where: { $0.date == DayDate("2026-11-12") })?.estimated == false)
}

@Test func testKalenderDagGransStockholm() {
    // 23:30 UTC den 5 november är 00:30 den 6 november i Stockholm.
    let now = Date(timeIntervalSince1970: 1_793_921_400) // 2026-11-05T23:30:00Z
    #expect(StockholmClock.today(now: now) == DayDate("2026-11-06"))
    let all = days(WideLayout.calendar(schedule: nil, now: now, weeks: 1))
    #expect(all.first(where: \.isToday)?.date == DayDate("2026-11-06"))
}

@Test func testKalenderIgnorerarSparadeFalt() throws {
    var s = try schedule([event("2026-11-09", ["rest"])])
    // Sparade `today`, `next` och `summary` i svaret får inte påverka kalendern.
    let r = try #require(s.response)
    s.response = AddressResponse(today: DayDate("2020-01-01")!, address: r.address, next: r.next, summary: "Fel text", events: r.events, bins: r.bins, fractions: r.fractions, links: r.links, updatedAt: r.updatedAt)
    let all = days(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 2))
    #expect(all.first(where: \.isToday)?.date == DayDate("2026-11-06"))
    #expect(all.first(where: { $0.date == DayDate("2026-11-09") })?.fractions.map(\.id) == ["rest"])
}

// MARK: Kortens rubrik

@Test func testKortetsRubrikNamnerAnnanAdress() {
    #expect(WideLayout.cardTitle("Välj område igen", addressName: "Stugan") == "Stugan: Välj område igen")
    #expect(WideLayout.cardTitle("Välj område igen", addressName: nil) == "Välj område igen")
    #expect(WideLayout.cardTitle("Välj område igen", addressName: "") == "Välj område igen")
}

// MARK: Valet i scenen

@Test func testSparatValAterstallsMedSinNyckel() {
    let list = [address("a", primary: true), address("b")]
    let stored = WideLayout.storageID(for: key("b"))
    #expect(WideLayout.restoredSelection(storageID: stored, addresses: list) == key("b"))
}

@Test func testSparatValForBorttagenAdressGerHuvudadressen() {
    let stored = WideLayout.storageID(for: key("b"))
    #expect(WideLayout.restoredSelection(storageID: stored, addresses: [address("a"), address("c", primary: true)]) == key("c"))
    #expect(WideLayout.restoredSelection(storageID: "", addresses: [address("a"), address("c", primary: true)]) == key("c"))
    #expect(WideLayout.restoredSelection(storageID: stored, addresses: []) == nil)
}

@Test func testNyckelnArSammaForSammaAdress() {
    #expect(WideLayout.storageID(for: key("a")) == WideLayout.storageID(for: key("a")))
    #expect(WideLayout.storageID(for: key("a")) != WideLayout.storageID(for: key("b")))
}

// MARK: Sidopanelens datum

private func entry(_ events: [PickupEvent], at iso: String) throws -> HomeContent.Entry {
    let home = address("a", name: "Hemma", primary: true)
    let content = HomeContent.make(addresses: [home], schedules: [home.key: try schedule(events)], settings: ReminderSettings(), now: noon(iso))
    return try #require(content.primary)
}

@Test func testSidopanelensDatumArNastaTomning() throws {
    let row = try entry([event("2026-11-09", ["rest"]), event("2026-11-12", ["papper"])], at: "2026-11-06")
    #expect(WideLayout.sidebarDate(for: row.status) == WideLayout.SidebarDate(weekday: "MÅN", day: "9"))
}

@Test func testSidopanelensDatumTorsdagOchUppskattat() throws {
    let row = try entry([event("2026-11-12", ["papper"], estimated: true)], at: "2026-11-06")
    #expect(WideLayout.sidebarDate(for: row.status) == WideLayout.SidebarDate(weekday: "TORS", day: "12"))
    #expect(row.summary.hasPrefix("ca "))
}

@Test func testSidopanelensDatumRaknasISverige() throws {
    // 23:30 UTC den 8 november är redan den 9 november i Stockholm, så tömningen den 9:e är i dag.
    let home = address("a", name: "Hemma", primary: true)
    let late = try #require(ISO8601DateFormatter().date(from: "2026-11-08T23:30:00Z"))
    let content = HomeContent.make(addresses: [home], schedules: [home.key: try schedule([event("2026-11-09", ["rest"])])], settings: ReminderSettings(), now: late)
    let row = try #require(content.primary)
    #expect(WideLayout.sidebarDate(for: row.status) == WideLayout.SidebarDate(weekday: "MÅN", day: "9"))
}

@Test func testSidopanelenUtanKommandeHarInteDatum() throws {
    let row = try entry([event("2026-11-01", ["rest"])], at: "2026-11-06")
    #expect(WideLayout.sidebarDate(for: row.status) == nil)
}
