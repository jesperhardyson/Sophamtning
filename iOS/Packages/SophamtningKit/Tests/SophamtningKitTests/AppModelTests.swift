import Testing
import Foundation
import SophamtningKit

private final class TempDir {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("sophamtning-model-\(UUID().uuidString)", isDirectory: true)
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Ett API som räknar anropen per adress och dröjer lite, så att samtidiga anrop hinner överlappa.
private final class CountingAPI: SoporAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [URL: Int] = [:]
    private let response: AddressResponse

    init(response: AddressResponse) { self.response = response }

    func calls(for url: URL) -> Int { lock.withLock { counts[url, default: 0] } }
    var totalCalls: Int { lock.withLock { counts.values.reduce(0) { $0 + $1 } } }

    func address(url: URL) async throws -> AddressResponse {
        lock.withLock { counts[url, default: 0] += 1 }
        try await Task.sleep(for: .milliseconds(50))
        return response
    }
    func search(query: String, source: String?) async throws -> SearchResponse { fatalError() }
    func areas(place: String) async throws -> SearchResponse { fatalError() }
    func areas(place: String, lastEmptied: DayDate) async throws -> SearchResponse { fatalError() }
    func sources() async throws -> SourcesResponse { fatalError() }
}

private func response() throws -> AddressResponse {
    let url = try #require(Bundle.module.url(forResource: "adress", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(AddressResponse.self, from: Data(contentsOf: url))
}

private func hit(_ id: String) -> SearchHit {
    SearchHit(id: id, street: "Storgatan \(id)", locality: "Örebro", kommun: "Örebro", source: "orebro", detail: nil, selection: "address", notice: nil, areasUrl: nil,
              url: URL(string: "https://sopor.hardyson.se/api/v1/adress/orebro/\(id)")!)
}

private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor
private func makeModel(api: any SoporAPI, store: LocalStore) -> AppModel {
    AppModel(api: api, store: store, now: { fixedNow })
}

@Test @MainActor func samtidigaUppdateringarHamtarVarjeAdressEnGang() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let api = CountingAPI(response: try response())
    let model = makeModel(api: api, store: store)
    model.add(hit("1"))
    model.add(hit("2"))

    async let start: Void = model.refreshAll(manual: false)
    async let pull: Void = model.refreshAll(manual: true)
    _ = await (start, pull)

    #expect(api.calls(for: hit("1").url) == 1)
    #expect(api.calls(for: hit("2").url) == 1)
    #expect(model.schedule(for: AddressKey(source: "orebro", id: "1"))?.response != nil)
}

@Test @MainActor func uppdateringarKorAdressernaEnITaget() async throws {
    let temp = TempDir()
    let api = CountingAPI(response: try response())
    let model = makeModel(api: api, store: LocalStore(directory: temp.url))
    model.add(hit("1"))
    model.add(hit("2"))
    await model.refreshAll(manual: false)
    #expect(api.totalCalls == 2)
    // Inom timmen hämtas inget igen.
    await model.refreshAll(manual: true)
    #expect(api.totalCalls == 2)
}

@Test @MainActor func tillagdAdressSparasOchLaddasVidNastaStart() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: store)
    model.add(hit("1"))
    model.add(hit("1"))
    #expect(model.addresses.count == 1)
    #expect(model.addresses[0].isPrimary)
    #expect(store.addresses() == model.addresses)
    let restarted = makeModel(api: CountingAPI(response: try response()), store: store)
    #expect(restarted.addresses == model.addresses)
}

@Test @MainActor func borttagningTarBortAdressOchSparatSchema() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: store)
    model.add(hit("1"))
    model.add(hit("2"))
    await model.refreshAll(manual: false)
    let key = AddressKey(source: "orebro", id: "1")
    #expect(store.schedule(for: key) != nil)

    model.remove(key)
    #expect(model.addresses.map(\.key.id) == ["2"])
    #expect(model.addresses[0].isPrimary)
    #expect(model.schedule(for: key) == nil)
    #expect(store.schedule(for: key) == nil)
    #expect(store.addresses().map(\.key.id) == ["2"])
}

@Test @MainActor func misslyckadSparningBehallerTidigareLageOchVisarFel() async throws {
    // Lagringen går inte att skriva när katalogen i stället är en fil.
    let blocked = TempDir()
    try Data().write(to: blocked.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: LocalStore(directory: blocked.url))
    #expect(model.lastStorageError == nil)
    model.add(hit("1"))
    #expect(model.addresses.isEmpty)
    #expect(model.lastStorageError != nil)
    model.clearStorageError()
    #expect(model.lastStorageError == nil)
}

@Test @MainActor func misslyckadSparningAvForstaSvaretGerFelStalletForHamtar() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: store)
    model.add(hit("1"))
    // En fil där schemakatalogen ska ligga gör att scheman inte går att spara.
    try Data().write(to: temp.url.appendingPathComponent("schedules"))
    await model.refreshAll(manual: false)
    #expect(model.lastStorageError != nil)
    let schedule = try #require(model.schedule(for: AddressKey(source: "orebro", id: "1")))
    #expect(schedule.response == nil)
    #expect(schedule.lastError != nil)
    let content = HomeContent.make(addresses: model.addresses, schedules: model.cachedSchedules, settings: model.settings, now: fixedNow)
    #expect(content.primary?.status != .loading)
}

@Test @MainActor func borttagningUnderPagaendeUppdateringLamnarIngetSchemaKvar() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: store)
    model.add(hit("1"))
    model.add(hit("2"))
    let removed = AddressKey(source: "orebro", id: "1")
    let refresh = Task { await model.refreshAll(manual: false) }
    try await Task.sleep(for: .milliseconds(20))
    model.remove(removed)
    await refresh.value
    #expect(store.schedule(for: removed) == nil)
    #expect(model.schedule(for: removed) == nil)
    #expect(model.addresses.map(\.key.id) == ["2"])
}

@Test @MainActor func misslyckadBorttagningBehallerAdressen() async throws {
    let temp = TempDir()
    let store = LocalStore(directory: temp.url)
    let model = makeModel(api: CountingAPI(response: try response()), store: store)
    model.add(hit("1"))
    // Gör adressfilen oskrivbar genom att ersätta den med en katalog.
    let file = temp.url.appendingPathComponent("addresses.json")
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file.appendingPathComponent("x"), withIntermediateDirectories: true)

    model.remove(AddressKey(source: "orebro", id: "1"))
    #expect(model.addresses.map(\.key.id) == ["1"])
    #expect(model.lastStorageError != nil)
}

// MARK: Byte och bekräftelse av område

/// Ett API där varje område har sitt eget områdesmeddelande, som i `omrade-2027-trakt-8`.
private final class AreaAPI: SoporAPI, @unchecked Sendable {
    private let base: AddressResponse
    init(base: AddressResponse) { self.base = base }
    func address(url: URL) async throws -> AddressResponse {
        let message = SourceMessage(id: "omrade-2027-\(url.lastPathComponent)", title: "Områdena ändras", text: "Välj område igen.", url: nil,
                                    validFrom: DayDate("2026-11-17")!, validTo: DayDate("2027-03-31")!)
        return AddressResponse(today: base.today, address: base.address, next: base.next, summary: base.summary, events: base.events, bins: base.bins,
                               fractions: base.fractions, links: base.links, updatedAt: base.updatedAt, schedule: base.schedule, messages: [message])
    }
    func search(query: String, source: String?) async throws -> SearchResponse { fatalError() }
    func areas(place: String) async throws -> SearchResponse { fatalError() }
    func areas(place: String, lastEmptied: DayDate) async throws -> SearchResponse { fatalError() }
    func sources() async throws -> SourcesResponse { throw APIError.unexpected(500) }
}

/// Ett notiscenter som tillåter notiser och minns dem som visats direkt.
private final class DeliveryRecorder: NotificationScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []
    var delivered: [String] { lock.withLock { ids } }
    func authorization() async -> NotificationAuthorization { .authorized }
    func requestAuthorization() async -> Bool { true }
    func pending() async -> [PendingNotification] { [] }
    func schedule(_ notifications: [PlannedNotification]) async -> [String] { [] }
    func cancel(identifiers: [String]) async {}
    func deliverNow(identifier: String, title: String, body: String) async { lock.withLock { ids.append(identifier) } }
}

private func areaHit(_ id: String) -> SearchHit {
    SearchHit(id: id, street: "Trakt \(id)", locality: "Avesta", kommun: "Avesta", source: "avesta", detail: nil, selection: "area", notice: nil, areasUrl: nil,
              url: URL(string: "https://sopor.hardyson.se/api/v1/adress/avesta/\(id)")!)
}

private func key(_ id: String) -> AddressKey { AddressKey(source: "avesta", id: id) }

/// "Hemma" på trakt-8, huvudadress med notiser på, med hämtat schema och kortet om att området flyttar.
@MainActor
private func areaModel(_ temp: TempDir, scheduler: any NotificationScheduling = DeliveryRecorder()) async throws -> (model: AppModel, card: AreaChangeCard) {
    let model = AppModel(api: AreaAPI(base: try response()), store: LocalStore(directory: temp.url), now: { fixedNow }, scheduler: scheduler)
    model.add(areaHit("trakt-8"))
    model.setPrimary(key("trakt-8"))
    await model.refreshAll(manual: false)
    #expect(await model.setNotifications(true, for: key("trakt-8")) == .granted)
    let card = try #require(model.visibleAreaChanges.first)
    return (model, card)
}

@Test @MainActor func bekraftatOmradeStangerKortet() async throws {
    let (model, card) = try await areaModel(TempDir())
    let before = model.addresses
    model.confirmArea(card)
    #expect(model.visibleAreaChanges.isEmpty)
    #expect(model.addresses == before)
}

@Test @MainActor func nyttOmradeErsatterAdressen() async throws {
    let (model, card) = try await areaModel(TempDir())
    model.add(areaHit("trakt-3"))
    #expect(await model.replaceArea(card, with: key("trakt-3"), newWasSaved: false))
    let only = try #require(model.addresses.first)
    #expect(model.addresses.count == 1)
    #expect(only.key == key("trakt-3"))
    #expect(only.displayName == "Hemma")
    #expect(only.isPrimary)
    #expect(only.notificationsOn)
}

@Test @MainActor func nyttOmradesMeddelandeStangsOchArSett() async throws {
    let scheduler = DeliveryRecorder()
    let (model, card) = try await areaModel(TempDir(), scheduler: scheduler)
    model.add(areaHit("trakt-3"))
    await model.replaceArea(card, with: key("trakt-3"), newWasSaved: false)
    await model.refreshAll(manual: false, context: .background)
    #expect(model.schedule(for: key("trakt-3"))?.response?.messages.map(\.id) == ["omrade-2027-trakt-3"])
    #expect(model.visibleAreaChanges.isEmpty)
    #expect(scheduler.delivered.isEmpty)
}

@Test @MainActor func efterfoljarenFannsRedan() async throws {
    let (model, card) = try await areaModel(TempDir())
    model.add(areaHit("trakt-4-norr"))
    model.rename(key("trakt-4-norr"), to: "Stugan")
    #expect(await model.replaceArea(card, with: key("trakt-4-norr"), newWasSaved: true))
    let only = try #require(model.addresses.first)
    #expect(model.addresses.count == 1)
    #expect(only.key == key("trakt-4-norr"))
    #expect(only.displayName == "Stugan")
    #expect(only.isPrimary)
    #expect(only.notificationsOn)
}

@Test @MainActor func efterfoljarenBehallerPaslagenPaminnelse() async throws {
    let (model, card) = try await areaModel(TempDir())
    model.add(areaHit("trakt-4-norr"))
    model.rename(key("trakt-4-norr"), to: "Stugan")
    _ = await model.setNotifications(false, for: card.address)
    _ = await model.setNotifications(true, for: key("trakt-4-norr"))
    #expect(await model.replaceArea(card, with: key("trakt-4-norr"), newWasSaved: true))
    #expect(model.addresses.first?.notificationsOn == true)
}

@Test @MainActor func efterfoljarenSomArHuvudadressForblirDet() async throws {
    let temp = TempDir()
    let model = AppModel(api: AreaAPI(base: try response()), store: LocalStore(directory: temp.url), now: { fixedNow }, scheduler: DeliveryRecorder())
    model.add(areaHit("trakt-1"))
    model.add(areaHit("trakt-4-norr"))
    model.setPrimary(key("trakt-4-norr"))
    await model.refreshAll(manual: false)
    let card = AreaChangeCard(address: key("trakt-1"), kind: .moved, message: nil, title: "", text: "", buttonTitle: "")
    #expect(await model.replaceArea(card, with: key("trakt-4-norr"), newWasSaved: true))
    #expect(model.addresses.map(\.key) == [key("trakt-4-norr")])
    #expect(model.addresses.first?.isPrimary == true)
}
