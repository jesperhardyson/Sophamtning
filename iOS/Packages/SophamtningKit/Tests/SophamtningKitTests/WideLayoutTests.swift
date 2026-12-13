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

// MARK: Hjälten

@Test func testHjaltenRaknarDagarKvar() throws {
    let row = try entry([event("2026-11-09", ["rest", "mat"])], at: "2026-11-06")
    guard case .upcoming(let pickup) = row.status else { Issue.record("Ingen kommande tömning"); return }
    let hero = WideLayout.hero(for: pickup)
    #expect(hero.label == "NÄSTA TÖMNING · MÅNDAG 9 NOVEMBER")
    #expect(hero.value == "3")
    #expect(hero.unit == "dagar kvar")
    #expect(hero.estimated == false)
    #expect(hero.accessibilityLabel.contains("Restavfall"))
}

@Test func testHjaltenIDagOchIMorgon() throws {
    let today = try entry([event("2026-11-06", ["rest"])], at: "2026-11-06")
    let tomorrow = try entry([event("2026-11-07", ["rest"])], at: "2026-11-06")
    guard case .upcoming(let a) = today.status, case .upcoming(let b) = tomorrow.status else { Issue.record("Ingen kommande tömning"); return }
    #expect(WideLayout.hero(for: a).value == "I dag")
    #expect(WideLayout.hero(for: a).unit == nil)
    #expect(WideLayout.hero(for: b).value == "I morgon")
    #expect(WideLayout.hero(for: b).unit == nil)
}

@Test func testHjaltenUppskattatVisarCa() throws {
    let row = try entry([event("2026-11-12", ["papper"], estimated: true)], at: "2026-11-06")
    guard case .upcoming(let pickup) = row.status else { Issue.record("Ingen kommande tömning"); return }
    let hero = WideLayout.hero(for: pickup)
    #expect(hero.estimated)
    #expect(hero.label == "NÄSTA TÖMNING · CA TORSDAG 12 NOVEMBER")
    #expect(hero.value == "6")
}

@Test func testHjaltenUppskattatIDagMedGemen() throws {
    // "ca" står före nedräkningen, så den skrivs som "Ca i dag" på iPhone: "ca i dag", aldrig "ca I dag".
    let today = try entry([event("2026-11-06", ["rest"], estimated: true)], at: "2026-11-06")
    let tomorrow = try entry([event("2026-11-07", ["rest"], estimated: true)], at: "2026-11-06")
    guard case .upcoming(let a) = today.status, case .upcoming(let b) = tomorrow.status else { Issue.record("Ingen kommande tömning"); return }
    #expect(WideLayout.hero(for: a).estimated)
    #expect(WideLayout.hero(for: a).value == "i dag")
    #expect(WideLayout.hero(for: b).value == "i morgon")
}

@Test func testHjaltenRaknasISverige() throws {
    // 23:30 UTC den 8 november är redan den 9 november i Stockholm, så tömningen den 9:e är i dag.
    let home = address("a", name: "Hemma", primary: true)
    let late = try #require(ISO8601DateFormatter().date(from: "2026-11-08T23:30:00Z"))
    let content = HomeContent.make(addresses: [home], schedules: [home.key: try schedule([event("2026-11-09", ["rest"])])], settings: ReminderSettings(), now: late)
    let primary = try #require(content.primary)
    guard case .upcoming(let pickup) = primary.status else { Issue.record("Ingen kommande tömning"); return }
    #expect(WideLayout.hero(for: pickup).value == "I dag")
}

// MARK: Kalenderns texter

@Test func testKalenderRubrikMedAr() {
    let november = WideLayout.calendarHeading(now: noon("2026-11-06"))
    #expect(november.month == "November")
    #expect(november.year == "2026")
    // 23:30 UTC den 31 december är redan januari i Stockholm.
    let newYear = Date(timeIntervalSince1970: 1_798_759_800) // 2026-12-31T23:30:00Z
    let january = WideLayout.calendarHeading(now: newYear)
    #expect(january.month == "Januari")
    #expect(january.year == "2027")
}

@Test func testKalenderCellMedCaOchVoiceOver() throws {
    let s = try schedule([event("2026-11-09", ["rest", "mat"]), event("2026-11-12", ["papper"], estimated: true)])
    let all = days(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 2))
    let monday = try #require(all.first { $0.date == DayDate("2026-11-09") })
    let thursday = try #require(all.first { $0.date == DayDate("2026-11-12") })
    let today = try #require(all.first { $0.isToday })
    #expect(WideLayout.cellLabel(monday) == "9")
    #expect(WideLayout.cellLabel(thursday) == "ca 12")
    #expect(WideLayout.accessibilityLabel(monday) == "Måndag 9 november. Restavfall, Matavfall")
    #expect(WideLayout.accessibilityLabel(thursday).hasPrefix("Ca torsdag 12 november. "))
    #expect(WideLayout.accessibilityLabel(today) == "I dag, fredag 6 november")
}

@Test func testKalenderListanHarBaraKommandeHamtningsdagar() throws {
    let s = try schedule([event("2026-11-03", ["rest"]), event("2026-11-09", ["rest"]), event("2026-11-12", ["papper"], estimated: true)])
    let list = WideLayout.pickupDays(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 5))
    #expect(list.map(\.date) == [DayDate("2026-11-09"), DayDate("2026-11-12")])
    #expect(list.map(WideLayout.listDate) == ["Mån 9 nov", "ca tors 12 nov"])
}

// MARK: Avvikelser och varningar

private func noted(_ iso: String, _ fractions: [String], from original: String? = nil, warning: String? = nil) -> PickupEvent {
    PickupEvent(date: DayDate(iso)!, fractions: fractions, estimated: false, deviation: original.map { Deviation(originalDate: DayDate($0), reason: "Helgdag") }, warning: warning, labels: [:])
}

private func detail(_ events: [PickupEvent], at iso: String) throws -> AddressDetail {
    AddressDetail.make(address: address("a", name: "Hemma", primary: true), schedule: try schedule(events), settings: ReminderSettings(), sourceName: nil, now: noon(iso))
}

@Test func testKalenderdagenHarAvvikelseOchVarning() throws {
    let s = try schedule([
        event("2026-11-09", ["rest"]),
        noted("2026-11-17", ["mat"], from: "2026-11-16"),
        noted("2026-11-17", ["rest"], warning: "Ställ ut kärlet kl. 6."),
        noted("2026-11-20", [], warning: "Ingen hämtning"),
    ])
    let all = days(WideLayout.calendar(schedule: s, now: noon("2026-11-06"), weeks: 3))
    let moved = try #require(all.first { $0.date == DayDate("2026-11-17") })
    #expect(moved.deviation == "Flyttad från mån 16 nov")
    #expect(moved.warning == "Ställ ut kärlet kl. 6.")
    #expect(WideLayout.hasNote(moved))
    #expect(WideLayout.accessibilityLabel(moved) == "Tisdag 17 november. Matavfall, Restavfall. Flyttad från mån 16 nov. Ställ ut kärlet kl. 6.")
    // En dag utan fraktioner är ingen hämtningsdag, och får ingen markering, som i adressvyns rader.
    let empty = try #require(all.first { $0.date == DayDate("2026-11-20") })
    #expect(!WideLayout.hasNote(empty))
    // En passerad dag har ingen rad under kalendern, och får ingen markering.
    let past = days(WideLayout.calendar(schedule: try schedule([noted("2026-11-03", ["rest"], from: "2026-11-02")]), now: noon("2026-11-06"), weeks: 1))
    #expect(past.allSatisfy { !WideLayout.hasNote($0) })
    let plain = try #require(all.first { $0.date == DayDate("2026-11-09") })
    #expect(!WideLayout.hasNote(plain))
    #expect(WideLayout.accessibilityLabel(plain) == "Måndag 9 november. Restavfall")
}

@Test func testAvvikelseEfterNastaTomningStarUnderKalendern() throws {
    // Med tre datum finns ingen länk till Hela schemat, så avvikelsen den 17:e måste stå under kalendern.
    let d = try detail([
        noted("2026-11-09", ["rest"], from: "2026-11-08"),
        noted("2026-11-17", ["mat"], from: "2026-11-16"),
        noted("2026-11-23", ["rest"], warning: "Vägarbete"),
    ], at: "2026-11-06")
    #expect(!d.hasFullSchedule)
    let month = WideLayout.calendar(schedule: try schedule([]), now: noon("2026-11-06"), weeks: 5)
    let notes = WideLayout.scheduleNotes(detail: d, month: month, listed: false)
    // Nästa tömning står i hjälten och tas inte med.
    #expect(notes.map(\.date) == [DayDate("2026-11-17"), DayDate("2026-11-23")])
    #expect(notes.first?.deviation == "Flyttad från mån 16 nov")
    #expect(notes.last?.warning == "Vägarbete")
    // Som lista visar kalendern texterna själv, och inget står två gånger.
    #expect(WideLayout.scheduleNotes(detail: d, month: month, listed: true).isEmpty)
}

@Test func testAvvikelseEfterKalendernSomIphoneVisarFoljerMed() throws {
    // Tömning en gång i månaden: den andra kommande ligger efter kalenderns fem veckor, men står under Kommande på iPhone.
    let d = try detail([
        event("2026-11-09", ["rest"]),
        noted("2026-12-14", ["rest"], from: "2026-12-13"),
        noted("2027-01-11", ["rest"], warning: "Helg"),
        noted("2027-02-08", ["rest"], warning: "Helg"),
        noted("2027-03-08", ["rest"], warning: "Helg"),
    ], at: "2026-11-06")
    let month = WideLayout.calendar(schedule: nil, now: noon("2026-11-06"), weeks: 5)
    #expect(d.upcoming.map(\.date.iso) == ["2026-12-14", "2027-01-11", "2027-02-08"])
    let dates = ["2026-12-14", "2027-01-11", "2027-02-08"].compactMap(DayDate.init)
    #expect(WideLayout.scheduleNotes(detail: d, month: month, listed: false).map(\.date) == dates)
    #expect(WideLayout.scheduleNotes(detail: d, month: month, listed: true).map(\.date) == dates)
}

// MARK: Sidopanelens rad

@Test func testSidopanelensPaminnelseForOvrigAdressArRadens() throws {
    let home = address("a", name: "Hemma", primary: true)
    var cabin = address("b", name: "Stugan")
    cabin.notificationsOn = true
    let content = HomeContent.make(addresses: [home, cabin], schedules: [home.key: try schedule([event("2026-11-09", ["rest"])]), cabin.key: try schedule([event("2026-11-10", ["mat"])])], settings: ReminderSettings(), now: noon("2026-11-06"), remindersDenied: true)
    let row = try #require(content.others.first)
    #expect(WideLayout.sidebarReminder(for: row) == .denied)
    #expect(WideLayout.sidebarAccessibilityLabel(for: row).hasSuffix(", Notiser är avstängda i iOS"))
}

@Test func testSidopanelensPaminnelseForHuvudadressenArKortetsFot() throws {
    var home = address("a", name: "Hemma", primary: true)
    home.notificationsOn = true
    let schedules = [home.key: try schedule([event("2026-11-09", ["rest"])])]
    let allowed = try #require(HomeContent.make(addresses: [home], schedules: schedules, settings: ReminderSettings(), now: noon("2026-11-06")).primary)
    let line = try #require(allowed.reminder?.line)
    #expect(WideLayout.sidebarReminder(for: allowed) == .scheduled(line))
    #expect(WideLayout.sidebarAccessibilityLabel(for: allowed).hasSuffix(", \(line)"))
    // Nekade notiser: samma text som rutan på huvudkortet.
    let denied = try #require(HomeContent.make(addresses: [home], schedules: schedules, settings: ReminderSettings(), now: noon("2026-11-06"), remindersAllowed: false, remindersDenied: true).primary)
    #expect(WideLayout.sidebarReminder(for: denied) == .denied)
    // Påminnelse av: ingen rad.
    home.notificationsOn = false
    let off = try #require(HomeContent.make(addresses: [home], schedules: schedules, settings: ReminderSettings(), now: noon("2026-11-06")).primary)
    #expect(WideLayout.sidebarReminder(for: off) == nil)
    #expect(WideLayout.sidebarAccessibilityLabel(for: off) == off.accessibilityLabel)
}

// MARK: Meddelanden överst

@Test func testMeddelandenOverstNarAnnanAdressArVald() throws {
    var home = address("a", name: "Hemma", primary: true)
    home.notificationsOn = true
    let content = HomeContent.make(addresses: [home, address("b", name: "Stugan")], schedules: [home.key: try schedule([event("2026-11-09", ["rest"])])], settings: ReminderSettings(), now: noon("2026-11-06"), remindersAllowed: false, remindersDenied: true)
    let primary = try #require(content.primary)
    // Stugan har inga påminnelser att visa: allt från huvudkortet och hemskärmen står överst.
    let other = WideLayout.topNotices(selected: key("b"), primary: primary, showsReminders: false, primaryPlaceOutHasContent: true)
    #expect(other == WideLayout.TopNotices(reminderError: true, liveActivity: true, deniedNotifications: true, primaryPlaceOut: true))
    // Stugan visar Påminnelser: felet och rutan om nekade notiser står där, men Live Activity gäller huvudadressen.
    let withReminders = WideLayout.topNotices(selected: key("b"), primary: primary, showsReminders: true, primaryPlaceOutHasContent: false)
    #expect(withReminders == WideLayout.TopNotices(reminderError: false, liveActivity: true, deniedNotifications: false, primaryPlaceOut: false))
}

@Test func testMeddelandenOverstNarHuvudadressenArVald() throws {
    var home = address("a", name: "Hemma", primary: true)
    home.notificationsOn = true
    let content = HomeContent.make(addresses: [home], schedules: [home.key: try schedule([event("2026-11-09", ["rest"])])], settings: ReminderSettings(), now: noon("2026-11-06"), remindersAllowed: false, remindersDenied: true)
    let primary = try #require(content.primary)
    // Sektionen Påminnelser visar allt, och huvudadressens rad för Utställt står redan under hjälten.
    #expect(WideLayout.topNotices(selected: key("a"), primary: primary, showsReminders: true, primaryPlaceOutHasContent: true)
        == WideLayout.TopNotices(reminderError: false, liveActivity: false, deniedNotifications: false, primaryPlaceOut: false))
    // Utan sektionen Påminnelser står felen överst i stället.
    #expect(WideLayout.topNotices(selected: key("a"), primary: primary, showsReminders: false, primaryPlaceOutHasContent: true)
        == WideLayout.TopNotices(reminderError: true, liveActivity: true, deniedNotifications: true, primaryPlaceOut: false))
}
