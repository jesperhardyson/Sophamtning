import Testing
import Foundation
import SophamtningKit

private let today = DayDate("2026-12-10")!
private let url = URL(string: "https://sopor.hardyson.se/api/v1/adress/avesta/x")!

private let flytt = SourceMessage(id: "omrade-2027-trakt-8", title: "Områdena ändras", text: "Bor du på någon av orterna, välj område igen.", url: nil,
                                  validFrom: DayDate("2026-11-17")!, validTo: DayDate("2027-03-31")!)
private let vanligt = SourceMessage(id: "nya-trakter-2027", title: "Nya trakter", text: "Text.", url: nil,
                                    validFrom: DayDate("2026-11-17")!, validTo: DayDate("2027-03-31")!)

private func saved(_ id: String, name: String, source: String = "avesta") -> SavedAddress {
    SavedAddress(key: AddressKey(source: source, id: id), url: url, street: "Gata", locality: "Avesta", kommun: "Avesta", detail: nil, selection: "area",
                 displayName: name, isPrimary: false, addedAt: Date(timeIntervalSince1970: 0))
}

private let successors = [
    AreaSuccessor(id: "trakt-7", name: "Trakt 7", label: "Område 7", day: "Torsdag, jämn vecka", url: url),
    AreaSuccessor(id: "trakt-8", name: "Trakt 8", label: nil, day: "Fredag", url: url),
]

private func response(messages: [SourceMessage] = [], area: AreaDetails? = nil) throws -> AddressResponse {
    let fixture = try #require(Bundle.module.url(forResource: "adress", withExtension: "json", subdirectory: "Fixtures"))
    let b = try JSONDecoder().decode(AddressResponse.self, from: Data(contentsOf: fixture))
    return AddressResponse(today: b.today, address: b.address, next: b.next, summary: b.summary, events: b.events, bins: b.bins, fractions: b.fractions,
                           links: b.links, updatedAt: b.updatedAt, schedule: b.schedule, messages: messages, area: area)
}

private func retiredArea(label: String? = "Område 4") -> AreaDetails {
    AreaDetails(day: "Måndag", label: label, places: [], retiredOn: DayDate("2028-01-01")!, replacedBy: successors)
}

@Test func flyttadeOrter() throws {
    let a = saved("trakt-8", name: "Hemma")
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [flytt])], memory: SourceMessageMemory(), today: today)
    #expect(cards.count == 1)
    #expect(cards[0].kind == .moved)
    #expect(cards[0].title == flytt.title)
    #expect(cards[0].text == flytt.text)
    #expect(cards[0].buttonTitle == "Välj område igen")
    #expect(cards[0].closable)
    #expect(cards[0].id == "avesta/trakt-8")
}

@Test func stangtKortVisasInte() throws {
    let a = saved("trakt-8", name: "Hemma")
    var memory = SourceMessageMemory()
    memory.dismiss(SourceMessageKey(source: "avesta", id: flytt.id))
    #expect(AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [flytt])], memory: memory, today: today).isEmpty)
}

@Test func tvaAdresserHosSammaKalla() throws {
    let hemma = saved("trakt-1", name: "Hemma")
    let stugan = saved("trakt-8", name: "Stugan")
    let r = try response(messages: [flytt])
    let cards = AreaChanges.cards(addresses: [hemma, stugan], responses: [stugan.key: r], memory: SourceMessageMemory(), today: today)
    #expect(cards.count == 1)
    #expect(cards[0].buttonTitle == "Välj område igen för Stugan")
    #expect(cards[0].address == stugan.key)
}

@Test func kortenFoljerAdresslistansOrdning() throws {
    let a = saved("trakt-8", name: "A", source: "x")
    let b = saved("trakt-8", name: "B", source: "y")
    let r = try response(messages: [flytt])
    let cards = AreaChanges.cards(addresses: [b, a], responses: [a.key: r, b.key: r], memory: SourceMessageMemory(), today: today)
    #expect(cards.map(\.address) == [b.key, a.key])
}

@Test func nedlagtMedMeddelande() throws {
    let a = saved("trakt-8", name: "Hemma")
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [flytt], area: retiredArea())], memory: SourceMessageMemory(), today: today)
    #expect(cards.count == 1)
    #expect(cards[0].kind == .retired(on: DayDate("2028-01-01")!, successors: successors))
    #expect(cards[0].text == flytt.text)
    #expect(cards[0].buttonTitle == "Välj nytt område")
    #expect(!cards[0].closable)
}

@Test func nedlagtUtanMeddelande() throws {
    let a = saved("trakt-4", name: "Hemma")
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(area: retiredArea())], memory: SourceMessageMemory(), today: today)
    #expect(cards.count == 1)
    #expect(cards[0].message == nil)
    #expect(cards[0].text == "Område 4 läggs ner 1 januari 2028. Välj ditt nya område.")
}

@Test func nedlagtUtanMeddelandeSammaAr() throws {
    let a = saved("trakt-4", name: "Hemma")
    let area = AreaDetails(day: "Måndag", label: "Område 4", places: [], retiredOn: DayDate("2026-12-31")!, replacedBy: successors)
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(area: area)], memory: SourceMessageMemory(), today: today)
    #expect(cards[0].text == "Område 4 läggs ner 31 december. Välj ditt nya område.")
}

@Test func nedlagtStangtIMinnet() throws {
    let a = saved("trakt-8", name: "Hemma")
    var memory = SourceMessageMemory()
    memory.dismiss(SourceMessageKey(source: "avesta", id: flytt.id))
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [flytt], area: retiredArea())], memory: memory, today: today)
    #expect(cards.count == 1)
    #expect(!cards[0].closable)
}

@Test func vanligaMeddelandenGerInteKort() throws {
    let a = saved("trakt-8", name: "Hemma")
    #expect(AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [vanligt])], memory: SourceMessageMemory(), today: today).isEmpty)
    #expect(!AreaChanges.isAreaMessage(vanligt))
    #expect(AreaChanges.isAreaMessage(flytt))
}

@Test func meddelandeSomInteGallerGerInteKort() throws {
    let a = saved("trakt-8", name: "Hemma")
    #expect(AreaChanges.cards(addresses: [a], responses: [a.key: try response(messages: [flytt])], memory: SourceMessageMemory(), today: DayDate("2027-04-01")!).isEmpty)
}

@Test func messageIdForNyttOmrade() {
    #expect(AreaChanges.messageId("omrade-2027-trakt-8", movedFrom: "trakt-8", to: "trakt-3") == "omrade-2027-trakt-3")
    #expect(AreaChanges.messageId("nya-trakter-2027", movedFrom: "trakt-8", to: "trakt-3") == nil)
    #expect(AreaChanges.messageId("omrade-2027-xtrakt-8", movedFrom: "trakt-8", to: "trakt-3") == nil)
    #expect(AreaChanges.messageId("omrade-2027-trakt-1", movedFrom: "trakt-8", to: "trakt-3") == nil)
}

@Test func efterfoljareSomTraffar() {
    let a = saved("trakt-4", name: "Hemma")
    let hits = AreaChanges.successorHits(for: a, successors: successors)
    #expect(hits.count == 2)
    #expect(hits[0].source == "avesta")
    #expect(hits[0].kommun == "Avesta")
    #expect(hits[0].id == "trakt-7")
    #expect(hits[0].url == url)
    #expect(hits[0].street == "Trakt 7")
    #expect(hits[0].selection == "area")
    #expect(hits[0].detail == "Torsdag, jämn vecka · Område 7")
    #expect(hits[1].detail == "Fredag")
}

@Test func nedlagtUtanLabelAnvanderGatan() throws {
    var a = saved("trakt-4", name: "Hemma")
    a.street = "Baggbo, Sonnbo m.fl."
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(area: retiredArea(label: nil))], memory: SourceMessageMemory(), today: today)
    #expect(cards[0].text.hasPrefix("Baggbo, Sonnbo m.fl. läggs ner"))
}

@Test func nedlagtUtanMeddelandeHarRubrik() throws {
    let a = saved("trakt-4", name: "Hemma")
    let cards = AreaChanges.cards(addresses: [a], responses: [a.key: try response(area: retiredArea())], memory: SourceMessageMemory(), today: today)
    #expect(cards[0].title == "Området läggs ner")
}

@Test func nedlagtMedTvaAdresserHosSammaKalla() throws {
    let hemma = saved("trakt-1", name: "Hemma")
    let stugan = saved("trakt-4", name: "Stugan")
    let cards = AreaChanges.cards(addresses: [hemma, stugan], responses: [stugan.key: try response(area: retiredArea())], memory: SourceMessageMemory(), today: today)
    #expect(cards[0].buttonTitle == "Välj nytt område för Stugan")
}
