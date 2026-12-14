import Foundation
import Observation

/// Appens tillstånd: sparade adresser, inställningar och hämtade scheman.
///
/// Ligger i paketet och inte i appmålet, så att uppdateringen och lagringsfelen går att testa med `swift test`.
@MainActor
@Observable
public final class AppModel {
    public private(set) var addresses: [SavedAddress]
    public private(set) var settings: ReminderSettings
    /// Det senaste lagringsfelet, tills det rensas med `clearStorageError()`. Då är det tidigare läget kvar.
    public internal(set) var lastStorageError: String?

    @ObservationIgnored var schedules: [AddressKey: CachedSchedule]
    @ObservationIgnored let store: LocalStore
    @ObservationIgnored private let refresher: ScheduleRefresher
    @ObservationIgnored public let api: any SoporAPI
    /// När källistan senast försökte hämtas utan att lyckas, så att inte varje tangenttryck hämtar på nytt.
    @ObservationIgnored private var failedSourcesAt: Date?
    @ObservationIgnored let now: @Sendable () -> Date
    /// Appens version och bygge, till exempel "1.0.1 (301)". Sparas med källistan.
    @ObservationIgnored private let appVersion: String?
    /// Den senaste köade uppdateringen. Nästa väntar på den, så att två anrop aldrig hämtar samtidigt.
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// Systemets tillstånd för notiser, senast läst. Läses om av `applyReminders()`.
    public private(set) var notificationAuthorization: NotificationAuthorization = .notDetermined
    /// Om några väntande notiser inte gick att lägga in, annars `nil`. Försöket upprepas vid nästa körning.
    public private(set) var reminderError: String?
    @ObservationIgnored let scheduler: any NotificationScheduling
    @ObservationIgnored private let activities: any LiveActivityScheduling
    /// Om Live Activities är påslagna i iOS, senast läst. Läses om av `applyReminders()`. Valet i appen ändras aldrig av det.
    public private(set) var liveActivitiesEnabled = true
    /// Om appen kan ha Live Activities alls. Falskt på Mac: då visas inget om dem, och ingen planeras.
    public var liveActivitiesSupported: Bool { activities.isSupported }
    /// Huvudadressens aktivitet hos systemet efter senaste planeringen, med den pågående först. Hemkortet visar den.
    public private(set) var currentLiveActivity: ExistingActivity?
    /// Om aktiviteten inte gick att lägga in, annars `nil`. Notisen står då kvar, och försöket upprepas vid nästa körning.
    public private(set) var liveActivityError: String?
    /// Mina egna utställda i `placed-out.json`, utan andras bockar. Hushållets rad visar en sådan som en väntande bock när
    /// hushållet saknar den. Läses om av `applyReminders()`.
    public private(set) var ownPlacedOut: Set<PlacedOut> = []
    /// Tömningar där hushållets bockar tystar påminnelsen, som planeraren fick vid senaste planeringen. Tillsammans med
    /// `ownPlacedOut` är det de tömningar som saknar påminnelser, så att texterna inte lovar en som planeraren tagit bort.
    public private(set) var householdSilencedPickups: Set<PlacedOut> = []
    /// Tömningar som redan är påminda: utställda, visade eller med en aktivitet som syns nu. Läses om av `applyReminders()`.
    private var handledPickups: Set<PlacedOut> = []
    /// Reservnotiser som väntar framför, med sina tider. Läses om av `applyReminders()`.
    private var reserveNotifications: [PlacedOut: Date] = [:]
    /// Tömningar med en väntande aktivitet hos systemet. Läses om av `applyReminders()`.
    private var pendingActivityPickups: Set<PlacedOut> = []
    /// Aktiviteter appen själv har tagit bort. Systemet listar dem en stund som avslutade, och det är inget svep.
    @ObservationIgnored private var removedActivityIds: Set<String> = []
    /// Ett tunt anrop som laddar om widgeten, till exempel `WidgetCenter.shared.reloadAllTimelines()` i appen.
    /// Paketet känner inte till WidgetKit. Widgeten läser bara från lagringen, så den laddas om när lagringen ändrats.
    @ObservationIgnored let widgetReloader: @MainActor () -> Void
    /// Varför `addresses.json` eller `settings.json` inte går att läsa, annars `nil`. Då skrivs filen aldrig över och inga
    /// notiser tas bort. `corrupt`: innehållet går inte att tolka. `unavailable`: läsningen misslyckades, till exempel skyddad data.
    private enum StoreIssue { case corrupt, unavailable }
    private var addressesIssue: StoreIssue?
    private var settingsIssue: StoreIssue?
    var addressesReadable: Bool { addressesIssue == nil }
    private var settingsReadable: Bool { settingsIssue == nil }
    /// Den senaste köade påminnelseuppdateringen, så att två aldrig körs samtidigt.
    @ObservationIgnored private var reminderQueue: Task<Void, Never>?
    /// Räknar om vyn när ett schema ändrats. `schedules` är ignorerat, och den här räknaren ersätter det.
    var scheduleRevision = 0
    /// Sedda och stängda meddelanden från källorna (beteendet finns i AppModel+SourceMessages.swift).
    var sourceMessageMemory = SourceMessageMemory()
    /// Om `source-messages.json` gick att läsa. Annars skickas inga notiser för meddelanden och filen skrivs inte över.
    @ObservationIgnored var sourceMessageMemoryKnown = true
    /// När källistan senast hämtades för att ett meddelande saknade källans namn, så att det görs högst en gång i timmen.
    @ObservationIgnored var sourceNamesFetchedAt: Date?

    // MARK: Hushållets tillstånd (beteendet finns i AppModel+Household.swift)

    /// Det senast kända hushållet, sparat i `household.json`.
    public internal(set) var household: HouseholdState
    /// Mina val för hushållet. Läses en gång vid start och skrivs sedan från minnet, aldrig läs-ändra-skriv från filen.
    public internal(set) var householdPreferences: HouseholdPreferences
    /// En rad som visas en gång, till exempel att man inte längre är med i hushållet. Rensas med `clearHouseholdNotice()`.
    public internal(set) var householdNotice: String?
    /// Sant när arket Hushåll ska öppnas, efter att jag gått med via en inbjudan. Nollställs med `householdSheetShown()`.
    public internal(set) var householdSheetRequested = false
    /// Ägarens namn från en accepterad inbjudan, tills hushållet har kommit som synkat läge.
    @ObservationIgnored var pendingWelcomeOwner: String?
    /// En inbjudan som väntar på svar om att lämna det nuvarande hushållet först. Bara i minnet, eftersom länken är hemlig.
    public internal(set) var pendingInvite: HouseholdInviteLink?
    /// Deltagare som jag själv just har tagit bort, så att jag inte får en rad om att de inte längre är med.
    @ObservationIgnored var removedByMe: Set<String> = []
    /// Namnet som senast skickades av sig självt i den här körningen. Ett namn som nekas skickas inte om och om igen.
    @ObservationIgnored var resentName: String?
    @ObservationIgnored let householdSync: any HouseholdSync
    /// Vilka som är med i hushållet. `nil` när synken inte hanterar det.
    @ObservationIgnored let membership: (any HouseholdMembership)?
    @ObservationIgnored var householdTask: Task<Void, Never>?
    /// Om `household.json` gick att läsa vid start. Annars får ett läge med fel aldrig ta bort några adresser.
    @ObservationIgnored var householdCacheKnown: Bool
    /// Egna bockar som redan skickats till hushållet i den här körningen, så att samma bock inte skickas två gånger.
    @ObservationIgnored var sentHouseholdMarks: Set<PlacedOut> = []
    /// Dagen då förbrukade bockar senast togs bort, så att det görs en gång per dag.
    @ObservationIgnored var lastRemoveExpiredDay: DayDate?
    /// Hur många lägen från hushållet som är behandlade. Testerna väntar på den.
    @ObservationIgnored var handledHouseholdStates = 0
    /// Hur många lägen från hushållet som behandlas just nu.
    @ObservationIgnored var householdStatesInProgress = 0

    public init(api: any SoporAPI, store: LocalStore, now: @escaping @Sendable () -> Date = { Date() }, scheduler: any NotificationScheduling = DisabledNotifications(), activities: any LiveActivityScheduling = DisabledLiveActivities(), widgetReloader: @escaping @MainActor () -> Void = {}, appVersion: String? = nil, household: any HouseholdSync = DisabledHousehold()) {
        self.appVersion = appVersion
        householdSync = household
        membership = household as? any HouseholdMembership
        self.scheduler = scheduler
        self.activities = activities
        self.widgetReloader = widgetReloader
        self.store = store
        self.now = now
        self.api = api
        refresher = ScheduleRefresher(api: api, store: store)
        let addresses: [SavedAddress]
        switch store.addressesState() {
        case .value(let saved): addresses = saved
        case .missing: addresses = []
        case .unreadable:
            addresses = []
            addressesIssue = .corrupt
        case .unavailable:
            addresses = []
            addressesIssue = .unavailable
        }
        self.addresses = addresses
        switch store.settingsState() {
        case .value(let saved): settings = saved
        case .missing: settings = ReminderSettings()
        case .unreadable:
            settings = ReminderSettings()
            settingsIssue = .corrupt
        case .unavailable:
            settings = ReminderSettings()
            settingsIssue = .unavailable
        }
        schedules = Dictionary(addresses.compactMap { address in
            store.schedule(for: address.key).map { (address.key, $0) }
        }, uniquingKeysWith: { first, _ in first })
        switch store.householdState() {
        case .value(let saved):
            self.household = saved
            householdCacheKnown = true
        case .missing:
            self.household = .empty
            householdCacheKnown = true
        case .unreadable, .unavailable:
            self.household = .empty
            householdCacheKnown = false
        }
        householdPreferences = store.householdPreferences()
        loadSourceMessageMemory()
    }

    /// Läser om adresser och inställningar som inte gick att läsa vid uppstart, till exempel skyddad data efter omstart.
    /// Först när läsningen lyckats ändras något, och dessförinnan skrivs ingen fil över.
    private func reloadStorageIfNeeded() {
        if !addressesReadable {
            switch store.addressesState() {
            case .value(let saved): adopt(saved)
            case .missing: adopt([])
            case .unreadable: addressesIssue = .corrupt
            case .unavailable: addressesIssue = .unavailable
            }
        }
        if !settingsReadable {
            switch store.settingsState() {
            case .value(let saved):
                settings = saved
                settingsIssue = nil
            case .missing:
                settings = ReminderSettings()
                settingsIssue = nil
            case .unreadable: settingsIssue = .corrupt
            case .unavailable: settingsIssue = .unavailable
            }
        }
    }

    private func adopt(_ saved: [SavedAddress]) {
        addresses = saved
        addressesIssue = nil
        schedules = Dictionary(saved.compactMap { address in
            store.schedule(for: address.key).map { (address.key, $0) }
        }, uniquingKeysWith: { first, _ in first })
        scheduleRevision += 1
        widgetReloader()
    }

    /// Filen som inte går att läsa, om någon. Hemskärmen visar då ett eget läge i stället för det tomma.
    /// `...Unreadable`: innehållet är skadat, och Börja om erbjuds. `...Unavailable`: filen går inte att läsa just nu,
    /// till exempel före upplåsning, och bara Försök igen erbjuds.
    public enum StorageProblem: Equatable, Sendable {
        case addressesUnreadable
        case addressesUnavailable
        case settingsUnreadable
        case settingsUnavailable
    }

    public var storageProblem: StorageProblem? {
        switch addressesIssue {
        case .corrupt: return .addressesUnreadable
        case .unavailable: return .addressesUnavailable
        case nil: break
        }
        switch settingsIssue {
        case .corrupt: return .settingsUnreadable
        case .unavailable: return .settingsUnavailable
        case nil: return nil
        }
    }

    /// "Försök igen": läser om filerna som inte gick att läsa.
    public func retryStorage() {
        reloadStorageIfNeeded()
        scheduleRevision += 1
        applyReminders()
    }

    /// "Börja om", efter bekräftelse, och bara för en fil vars innehåll är skadat. Filerna läses om först, och är de
    /// fungerande eller bara tillfälligt otillgängliga flyttas inget. Den skadade filen flyttas åt sidan och raderas inte.
    /// Är det adresserna börjar appen utan sparade adresser, och appens väntande notiser tas bort. Är det inställningarna
    /// används standardinställningarna. Går det inte att flytta filen ändras inget och `lastStorageError` är satt.
    public func startOver() async {
        reloadStorageIfNeeded()
        let date = now()
        if addressesIssue == .corrupt {
            do {
                try store.moveAsideAddresses(at: date)
            } catch {
                lastStorageError = "Kunde inte flytta den skadade filen. Inget har ändrats."
                return
            }
            addresses = []
            schedules = [:]
            addressesIssue = nil
            scheduleRevision += 1
            widgetReloader()
            let own = await scheduler.pending().map(\.identifier).filter { NotificationDiff.isOwn(identifier: $0) }
            if !own.isEmpty { await scheduler.cancel(identifiers: own) }
        }
        if settingsIssue == .corrupt {
            do {
                try store.moveAsideSettings(at: date)
            } catch {
                lastStorageError = "Kunde inte flytta den skadade filen. Inget har ändrats."
                return
            }
            settings = ReminderSettings()
            settingsIssue = nil
        }
        applyReminders()
    }

    /// Alla sparade scheman, för `HomeContent`. Läser `scheduleRevision`, så att vyer följer ändringar.
    public var cachedSchedules: [AddressKey: CachedSchedule] {
        _ = scheduleRevision
        return schedules
    }

    public func schedule(for key: AddressKey) -> CachedSchedule? {
        _ = scheduleRevision
        return schedules[key]
    }

    public var currentDate: Date { now() }

    public func clearStorageError() {
        lastStorageError = nil
    }

    // MARK: Uppdatering

    /// Uppdaterar alla adresser, en i taget. Anrop köas efter varandra: ett anrop som kommer medan
    /// ett annat pågår väntar, och adresser som då är nyss hämtade hoppas över av `RefreshPolicy`.
    /// `startingActivities` är falskt i bakgrunden, där en Live Activity aldrig får startas. `context` avgör om ett nytt
    /// meddelande från källan ger en notis (`.background`) eller bara visas som kort (`.foreground`).
    public func refreshAll(manual: Bool, startingActivities: Bool = true, context: RefreshContext = .foreground) async {
        let previous = queue
        let task = Task { @MainActor in
            await previous?.value
            await self.performRefresh(manual: manual, startingActivities: startingActivities)
            await self.noteSourceMessages(context: context)
        }
        queue = task
        // Avbryts anroparen (dra för att uppdatera lämnar skärmen) fortsätter köplatsen ändå.
        await task.value
    }

    private func performRefresh(manual: Bool, startingActivities: Bool) async {
        reloadStorageIfNeeded()
        var fetchedAny = false
        var savedAny = false
        for address in addresses {
            // En adress som tagits bort under tiden hämtas inte.
            guard addresses.contains(where: { $0.key == address.key }) else { continue }
            let outcome = await refresher.refresh(address, now: now(), manual: manual)
            if outcome == .fetched { fetchedAny = true }
            // Både ett nytt svar och ett noterat misslyckande ändrar det widgeten visar. `skipped` ändrar inget.
            if outcome != .skipped { savedAny = true }
            if addresses.contains(where: { $0.key == address.key }) {
                // En schemafil som inte går att läsa ersätter inte det som redan finns i minnet.
                var current: CachedSchedule?
                switch store.scheduleState(for: address.key) {
                case .value(let saved): current = saved
                case .missing: current = nil
                case .unreadable, .unavailable: current = schedules[address.key]
                }
                if outcome == .storageFailed {
                    lastStorageError = "Kunde inte spara schemat."
                    // Försöket gick inte att spara. Utan en markering i minnet skulle en ny adress stå kvar som "hämtar".
                    var attempted = current ?? CachedSchedule()
                    attempted.lastAttemptAt = now()
                    attempted.lastError = .unexpected(0)
                    current = attempted
                }
                schedules[address.key] = current
            } else {
                // Adressen togs bort medan hämtningen pågick, så schemat ska inte bli kvar.
                removeStoredSchedule(for: address.key)
            }
            scheduleRevision += 1
        }
        if savedAny { widgetReloader() }
        if fetchedAny { applyReminders(startingActivities: startingActivities) }
    }

    // MARK: Källor

    static let sourcesMaxAge: TimeInterval = 24 * 3600
    static let sourcesRetryAfter: TimeInterval = 3600

    /// Källistan för kommunfrågan: den sparade om den är högst ett dygn gammal och hämtades av samma appversion,
    /// annars hämtas en ny.
    /// Misslyckas hämtningen används den sparade listan, även om den är äldre. `nil` när inget är sparat och
    /// hämtningen misslyckas, och det betyder "okänt", aldrig "inga källor".
    public func sourceList() async -> [Source]? {
        let saved = store.sources()
        let current = now()
        if let saved, saved.appVersion == appVersion, current.timeIntervalSince(saved.fetchedAt) < Self.sourcesMaxAge {
            return saved.response.sources
        }
        // Finns en gammal lista väntar vi med nästa försök. Utan lista försöker vi varje gång, för Försök igen.
        if let saved, let failedSourcesAt, current.timeIntervalSince(failedSourcesAt) < Self.sourcesRetryAfter {
            return saved.response.sources
        }
        do {
            let fresh = try await api.sources()
            failedSourcesAt = nil
            // Listan är bara en cache. Går den inte att spara hämtas den på nytt nästa gång.
            try? store.setSources(CachedSources(response: fresh, fetchedAt: current, appVersion: appVersion))
            return fresh.sources
        } catch {
            // Ett avbrott (texten ändrades, skärmen stängdes) är inget misslyckande och skjuter inte upp nästa hämtning.
            if !(error is CancellationError) { failedSourcesAt = current }
            return saved?.response.sources
        }
    }

    // MARK: Adresser

    /// Sparar adressen. En adress som redan finns läggs inte till igen men räknas som sparad. Går sparandet
    /// fel är det tidigare läget kvar, `lastStorageError` är satt och svaret är `false`.
    @discardableResult
    public func add(_ hit: SearchHit) -> Bool {
        let key = AddressKey(source: hit.source, id: hit.id)
        guard !addresses.contains(where: { $0.key == key }) else { return true }
        // Den första adressen heter "Hemma", ett område får områdets namn och övriga gatan.
        let name = addresses.isEmpty ? "Hemma" : hit.street
        let address = SavedAddress(
            key: key,
            url: hit.url,
            street: hit.street,
            locality: hit.locality,
            kommun: hit.kommun,
            detail: hit.detail,
            selection: hit.selection,
            displayName: name,
            isPrimary: false,
            addedAt: now()
        )
        guard saveAddresses(AddressList.add(address, to: addresses)) else { return false }
        widgetReloader()
        return true
    }

    /// Tar bort adressen och dess sparade schema. Går sparandet av listan fel är allt kvar.
    public func remove(_ key: AddressKey) {
        guard saveAddresses(AddressList.remove(key, from: addresses)) else { return }
        schedules[key] = nil
        scheduleRevision += 1
        removeStoredSchedule(for: key)
        widgetReloader()
        applyReminders()
    }

    func removeStoredSchedule(for key: AddressKey) {
        do {
            try store.removeSchedule(for: key)
        } catch {
            lastStorageError = "Kunde inte ta bort det sparade schemat."
        }
    }

    @discardableResult
    func saveAddresses(_ updated: [SavedAddress]) -> Bool {
        guard addressesReadable else {
            lastStorageError = "Adresserna går inte att läsa just nu. Inget har ändrats."
            return false
        }
        do {
            try store.setAddresses(updated)
        } catch {
            lastStorageError = "Kunde inte spara adressen. Inget har ändrats."
            return false
        }
        addresses = updated
        return true
    }

    /// Byter namn. Ogiltigt namn (tomt eller över 60 tecken) eller lagringsfel ger `false` och ändrar ingenting.
    @discardableResult
    public func rename(_ key: AddressKey, to name: String) -> Bool {
        guard AddressList.validName(name) != nil else { return false }
        // Notisernas text innehåller namnet.
        defer { applyReminders() }
        guard saveAddresses(AddressList.rename(key, to: name, in: addresses)) else { return false }
        // Widgeten visar namnet.
        widgetReloader()
        return true
    }

    public func setPrimary(_ key: AddressKey) {
        guard saveAddresses(AddressList.setPrimary(key, in: addresses)) else { return }
        widgetReloader()
        applyReminders()
    }

    // MARK: Inställningar

    /// Opt-in: inget schemaläggs förrän valet är på. Stängs det av läggs notiserna in före att aktiviteterna tas bort.
    public func setLiveActivity(_ on: Bool) {
        var updated = settings
        updated.liveActivityOn = on
        guard saveSettings(updated) else { return }
        applyReminders()
    }

    /// Slår kvällen före eller samma morgon på eller av. Minst ett val är alltid på, så det sista går inte att stänga av. Då, eller
    /// vid lagringsfel, är allt kvar som förut. En aktivitet som stoppats glöms inte: Live Activity följer sitt eget val.
    @discardableResult
    public func setReminder(_ timing: ReminderTiming, on: Bool) -> Bool {
        var updated = settings
        switch timing {
        case .eveningBefore: updated.eveningOn = on
        case .sameMorning: updated.morningOn = on
        }
        guard updated.eveningOn || updated.morningOn else { return false }
        guard updated != settings else { return true }
        guard saveSettings(updated) else { return false }
        applyReminders()
        return true
    }

    /// Tiden för ett val: 15:00 till 23:00 kvällen före, 05:00 till 09:00 samma morgon, i steg om 15 minuter. Annars, eller vid
    /// lagringsfel, är allt kvar som förut. Live Activity har en egen tid, så notisens tid rör inte aktiviteten.
    @discardableResult
    public func setReminderMinutes(_ minutes: Int, for timing: ReminderTiming) -> Bool {
        guard ReminderSettings.isValid(minutes: minutes, for: timing) else { return false }
        // Samma tid igen är ingen ändring: inget sparas, och en bortsvept aktivitet startar inte om.
        guard minutes != settings.minutes(for: timing) else { return true }
        var updated = settings
        switch timing {
        case .eveningBefore: updated.reminderMinutes = minutes
        case .sameMorning: updated.morningMinutes = minutes
        }
        guard saveSettings(updated) else { return false }
        applyReminders()
        return true
    }

    /// När Live Activity visas, kvällen före eller samma morgon, oberoende av vilka notiser som är på. Aktiviteten får tiden som
    /// notisen för det nya valet har, och tiden kan sedan ändras. Vid lagringsfel är allt kvar som förut.
    @discardableResult
    public func setLiveActivityTiming(_ timing: ReminderTiming) -> Bool {
        guard timing != settings.liveActivityTiming else { return true }
        var updated = settings
        updated.liveActivityTiming = timing
        updated.liveActivityMinutes = settings.minutes(for: timing)
        guard saveSettings(updated) else { return false }
        forgetStoppedActivities()
        applyReminders()
        return true
    }

    /// Live Activityns egen tid, för dess val: 15:00 till 23:00 dagen före eller 05:00 till 09:00 samma morgon, i steg om 15
    /// minuter. En ändrad tid är ett nytt val, så en bortsvept aktivitet får starta igen. Samma tid igen ändrar ingenting. En
    /// ogiltig tid, eller ett lagringsfel, lämnar allt som förut.
    @discardableResult
    public func setLiveActivityMinutes(_ minutes: Int) -> Bool {
        guard ReminderSettings.isValid(minutes: minutes, for: settings.liveActivityTiming) else { return false }
        guard minutes != settings.liveActivityStartMinutes else { return true }
        var updated = settings
        updated.liveActivityMinutes = minutes
        guard saveSettings(updated) else { return false }
        forgetStoppedActivities()
        applyReminders()
        return true
    }

    /// En ändrad påminnelse är ett nytt val: en aktivitet som svepts bort eller försvunnit får starta igen med den nya tiden.
    /// Det som är markerat som utställt ändras inte. Går det inte att spara startar aktiviteten bara inte om.
    private func forgetStoppedActivities() {
        try? store.clearShown()
        try? store.clearEnded()
    }

    @discardableResult
    func saveSettings(_ updated: ReminderSettings) -> Bool {
        guard settingsReadable else {
            lastStorageError = "Inställningarna går inte att läsa just nu. Inget har ändrats."
            return false
        }
        do {
            try store.setSettings(updated)
        } catch {
            lastStorageError = "Kunde inte spara inställningen. Inget har ändrats."
            return false
        }
        settings = updated
        return true
    }

    // MARK: Påminnelser

    /// Notiser är på för adressen och iOS tillåter dem. `notificationsOn` är användarens val och ändras aldrig av systemets
    /// tillstånd, så den här är det visade läget.
    public func remindersOn(for address: SavedAddress) -> Bool {
        address.notificationsOn && notificationAuthorization == .authorized
    }

    /// Om tömningen redan är påmind: Utställt är tryckt eller aktiviteten visas eller har visats.
    public func handledPickup(key: AddressKey, date: DayDate) -> Bool {
        handledPickups.contains(PlacedOut(key: key, date: date))
    }

    /// Tiden för adressens väntande reservnotis, annars `nil`. Reserven kommer om aktiviteten inte syns eller bekräftas.
    public func reserveNotificationDate(for address: SavedAddress) -> Date? {
        guard remindersOn(for: address) else { return nil }
        let current = now()
        return reserveNotifications.filter { $0.key.key == address.key && $0.value > current }.values.min()
    }

    /// "Påminnelsen har passerat" gäller bara en adress med notiser på, och inte när tömningen i morgon redan är påmind,
    /// aktiviteten väntar eller en reservnotis ligger framför.
    public func missedReminderApplies(to address: SavedAddress) -> Bool {
        // Tömningen som dagens sista påminnelse gäller: i morgon med bara kvällen före, i dag när samma morgon är på.
        let day = ReminderTime.pickupDay(remindedOn: StockholmClock.today(now: now()), timing: settings.latestTiming)
        let pickup = PlacedOut(key: address.key, date: day)
        return remindersOn(for: address)
            && !handledPickups.contains(pickup)
            && !pendingActivityPickups.contains(pickup)
            && reserveNotifications[pickup].map { $0 <= now() } ?? true
    }

    /// "Tömning i morgon. Påminnelsen för i kväll har redan passerat." (eller "Tömning i dag. … i morse …") när en adress med
    /// påminnelser på har tömning som dagens påminnelse gäller och påminnelsetiden redan passerat. Ingen ersättningsnotis skickas, eftersom varje planering annars kunde skicka en ny.
    public var missedReminderText: String? {
        addresses.lazy.compactMap { self.missedReminderText(for: $0) }.first
    }

    /// Samma text för en adress, till exempel huvudadressen på hemkortet. `nil` när den inte gäller adressens nästa tömning.
    public func missedReminderText(for address: SavedAddress) -> String? {
        _ = scheduleRevision
        guard missedReminderApplies(to: address) else { return nil }
        return AddressDetail.missedReminder(events: schedules[address.key]?.response?.events ?? [], settings: settings, now: now())
    }

    /// Ersätter en adress som källan inte längre känner igen med en nyss sparad. Namn, huvudadress och notisval följer med,
    /// och den gamla tas bort först när den nya är sparad. Allt sparas i ett steg, så inga dubbla notiser blir kvar.
    @discardableResult
    public func replace(_ old: AddressKey, with new: AddressKey) -> Bool {
        replaceAddress(old, with: new, keepingNewName: false)
    }

    /// Bytet bakom `replace` och `replaceArea`. `keepingNewName` låter en adress som redan fanns sparad behålla sitt namn.
    func replaceAddress(_ old: AddressKey, with new: AddressKey, keepingNewName: Bool) -> Bool {
        guard old != new,
              let oldAddress = addresses.first(where: { $0.key == old }),
              let newAddress = addresses.first(where: { $0.key == new })
        else { return false }
        var merged = newAddress
        if !keepingNewName { merged.displayName = oldAddress.displayName }
        // En huvudadress ska alltid finnas kvar, även när den gamla adressen inte var det.
        merged.isPrimary = oldAddress.isPrimary || (keepingNewName && newAddress.isPrimary)
        // En adress som redan fanns sparad behåller också sin påminnelse om den var på.
        merged.notificationsOn = oldAddress.notificationsOn || (keepingNewName && newAddress.notificationsOn)
        let updated = addresses.compactMap { address -> SavedAddress? in
            if address.key == old { return nil }
            return address.key == new ? merged : address
        }
        guard saveAddresses(updated) else { return false }
        schedules[old] = nil
        scheduleRevision += 1
        removeStoredSchedule(for: old)
        widgetReloader()
        applyReminders()
        return true
    }

    /// Slår notiser för en adress på eller av. Frågan om tillstånd ställs först när de slås på och tillståndet
    /// inte är avgjort. `denied` betyder att iOS nekar. `failed` betyder att valet inte gick att spara eller att adressen
    /// inte finns, och då är `lastStorageError` satt. Att stänga av kräver inget tillstånd.
    public func setNotifications(_ on: Bool, for key: AddressKey) async -> PermissionResult {
        guard on else {
            return setNotificationsOn(false, for: key) ? .granted : .failed
        }
        guard addresses.contains(where: { $0.key == key }) else { return .failed }
        var status = await scheduler.authorization()
        if status == .notDetermined {
            status = await scheduler.requestAuthorization() ? .authorized : .denied
        }
        notificationAuthorization = status
        // Nekas tillstånd ändras aldrig `notificationsOn`. Valet är kvar och visas som av, så att notiserna planeras igen
        // när tillståndet kommer tillbaka.
        guard status == .authorized else { return .denied }
        return setNotificationsOn(true, for: key) ? .granted : .failed
    }

    /// Kortet "Vill du bli påmind?" på hemskärmen: efter att en adress har sparats, så länge ingen påminnelse är på och
    /// förslaget inte har besvarats. Inte när iOS har nekat notiser, eftersom knappen då inte kan slå på något, och bara
    /// när huvudadressen har en kommande hämtning, eftersom huvudkortet bara då har reglaget som visar vad som hände.
    public var showsReminderOffer: Bool {
        guard storageProblem == nil, !settings.reminderOfferShown, notificationAuthorization != .denied,
              !addresses.contains(where: \.notificationsOn),
              let primary = addresses.first(where: \.isPrimary),
              let events = schedule(for: primary.key)?.response?.events
        else { return false }
        return ScheduleLogic.nextPickup(events, today: StockholmClock.today(now: now())) != nil
    }

    /// "Inte nu", eller en påminnelse som slogs på: förslaget visas inte igen.
    public func dismissReminderOffer() {
        guard !settings.reminderOfferShown else { return }
        var updated = settings
        updated.reminderOfferShown = true
        saveSettings(updated)
    }

    private func setNotificationsOn(_ on: Bool, for key: AddressKey) -> Bool {
        guard addresses.contains(where: { $0.key == key }) else { return false }
        let updated = addresses.map { address in
            var copy = address
            if address.key == key { copy.notificationsOn = on }
            return copy
        }
        guard updated == addresses || saveAddresses(updated) else { return false }
        // En påminnelse som slås på besvarar förslaget, så att det inte kommer tillbaka om den stängs av igen. Påminnelsen
        // är redan sparad, så ett fel här rapporteras inte: det skulle säga att inget har ändrats.
        // En fil som inte gick att läsa skrivs aldrig över, som i `saveSettings`.
        if on, !settings.reminderOfferShown {
            settings.reminderOfferShown = true
            if settingsReadable { try? store.setSettings(settings) }
        }
        applyReminders()
        return true
    }

    /// Läser tillståndet, kör planeraren och ändrar bara skillnaden mot det som redan är schemalagt.
    /// Körs vid lyckad hämtning, när appen öppnas och när ett påminnelseval ändras. Uppdateringarna köas.
    /// `startingActivities` är falskt i bakgrunden: då startas ingen Live Activity, men de kan tas bort och uppdateras.
    public func applyReminders(startingActivities: Bool = true) {
        let previous = reminderQueue
        reminderQueue = Task { @MainActor in
            await previous?.value
            await self.performApplyReminders(startingActivities: startingActivities)
        }
    }

    /// Väntar tills köade påminnelseuppdateringar är klara.
    public func settleReminders() async {
        await reminderQueue?.value
    }

    /// Ordningen är planera, ändra aktiviteterna, läs dem på nytt, planera igen och ändra notiserna. En notis tas alltså bort först
    /// när aktiviteten faktiskt finns hos systemet. Ska en aktivitet bort läggs dess notis in före borttagningen, så att ingen
    /// tömning står utan påminnelse om processen dör mitt i. En ny aktivitet startas före borttagningen av den gamla, så att
    /// ett fel lämnar den gamla kvar.
    private func performApplyReminders(startingActivities: Bool) async {
        reloadStorageIfNeeded()
        // Går adresserna eller inställningarna inte att läsa vet appen inte vad användaren valt, så inget ändras.
        guard addressesReadable, settingsReadable else { return }
        let status = await scheduler.authorization()
        notificationAuthorization = status
        let systemAllows = activities.isSupported ? await activities.areEnabled() : false
        liveActivitiesEnabled = systemAllows

        let current = now()
        let today = StockholmClock.today(now: current)
        // Rensningen är bara städning. Lyckas den inte görs den nästa gång.
        try? store.prunePlacedOut(today: today)
        var placedOut: Set<PlacedOut>
        switch store.placedOutState() {
        case .value(let saved): placedOut = Set(saved)
        case .missing, .unreadable: placedOut = []
        // Det går inte att veta vad som är utställt, så inget ändras.
        case .unavailable: return
        }
        ownPlacedOut = placedOut
        // Andras bockar räknas som utställda bara i minnet, så att Ångra eller att valet stängs av ger tillbaka påminnelsen.
        let silenced = householdSilenced(today: today)
        householdSilencedPickups = silenced
        placedOut.formUnion(silenced)

        let primary = addresses.first(where: \.isPrimary)?.key
        let snapshot = await activities.current()
        recordShown(snapshot, now: current, today: today)
        let existing = snapshot.filter(\.phase.countsAsExisting).map(\.activity)
        // En väntande aktivitet vars start har passerat går inte att lita på, så den ersätter ingen notis.
        let counted = existing.filter { !LiveActivityDiff.isOverdue($0, now: current) }
        // Visad eller avslutad men inte längre kvar: bortsvept eller avslutad. Bara omstarten stoppas. Notisen rörs inte av det, och
        // bara en bevisat visad aktivitet släcker reserven (`shownActivities` i planeraren).
        let stopped = Set(store.shownActivities()).union(store.endedActivities()).subtracting(existing.map { PlacedOut(key: $0.key, date: $0.pickupDate) })
        let desired = reminderPlan(existing: counted, placedOut: placedOut.union(stopped), activitiesAllowed: systemAllows).liveActivity
        let todayContent = ReminderPlanner.activityContent(on: today, input: plannerInput(existing: counted, placedOut: placedOut, activitiesAllowed: systemAllows), household: inHousehold ? household : .empty)
        let householdMarked = inHousehold ? Set(household.marks.map(\.placedOut)) : []
        // Vem och när, "av Sofie · kl. 19:42", visas under rubriken i aktiviteten.
        let markDetails = inHousehold
            ? Dictionary(household.marks.map { ($0.placedOut, HouseholdTexts.placedOutSubtitle($0, participants: household.participants, myId: household.myId)) }, uniquingKeysWith: { first, _ in first })
            : [:]
        var actions = LiveActivityDiff.actions(desired: desired, existing: existing, today: today, enabled: settings.liveActivityOn, primary: primary, canStart: startingActivities, now: current, todayContent: todayContent, householdMarked: householdMarked, householdMarkDetails: markDetails, householdSilenced: silenced)
        // Utan läsbart schema för huvudadressen går det inte att planera någon ersättning, så dess aktiviteter står kvar.
        if settings.liveActivityOn, let primary, schedules[primary]?.response == nil {
            let protected = Set(existing.filter { $0.key == primary }.map(\.id))
            actions.removeAll { action in
                switch action {
                case .remove(let id), .end(let id, _): protected.contains(id)
                default: false
                }
            }
        }

        let removals = actions.compactMap { action -> String? in
            switch action {
            case .remove(let id), .end(let id, _): id
            default: nil
            }
        }
        // Aktiviteter som visar bocken för Utställt en kort stund innan de avslutas.
        var endings: [String: PickupActivityContent] = [:]
        for case .end(let id, let content) in actions { endings[id] = content }
        if !removals.isEmpty, status == .authorized {
            // Även en passerad väntande aktivitet finns kvar hos systemet, och dess reservnotis ska ligga kvar.
            let remaining = existing.filter { !removals.contains($0.id) }
            let safe = reminderPlan(existing: remaining, placedOut: placedOut, activitiesAllowed: systemAllows)
            await applyNotifications(safe.notifications, removing: false)
        }

        var notStarted: [PlannedLiveActivity] = []
        var startFailed = false
        for action in actions {
            switch action {
            case .remove, .end: break
            case .update(let id, let content): await activities.update(id: id, content: content)
            case .start(let activity):
                do {
                    try await activities.start(activity)
                    // En direktstart syns med en gång, och är bevis för att tömningen har visats.
                    if activity.startMode(now: current) == .immediately {
                        try? store.markShown([PlacedOut(key: activity.key, date: activity.pickupDate)], today: today)
                    }
                } catch is LiveActivityNotInForeground {
                    notStarted.append(activity)
                } catch {
                    notStarted.append(activity)
                    startFailed = true
                }
            }
        }
        for id in removals {
            // Kunde den nya inte startas är den gamla för samma tömning bättre än ingen.
            let activity = existing.first { $0.id == id }
            if notStarted.contains(where: { $0.key == activity?.key && $0.pickupDate == activity?.pickupDate }) { continue }
            removedActivityIds.insert(id)
            if let content = endings[id] {
                await activities.end(id: id, showing: content)
            } else {
                await activities.remove(id: id)
            }
        }
        // En inaktuell aktivitet räknas inte, och den visas inte längre med rätt innehåll.
        for item in snapshot where item.phase == .stale {
            removedActivityIds.insert(item.activity.id)
            await activities.remove(id: item.activity.id)
        }
        if startFailed {
            liveActivityError = "Live Activity kunde inte läggas in. Appen försöker igen nästa gång den öppnas."
        } else if notStarted.isEmpty, startingActivities || !settings.liveActivityOn {
            liveActivityError = nil
        }

        // Det är de aktiviteter som faktiskt finns nu som avgör om notisen behövs, inte de som skulle ha startats.
        let remainingNow = await activities.current()
            .filter { $0.phase.countsAsExisting && !removedActivityIds.contains($0.activity.id) }
            .map(\.activity)
        let actual = remainingNow.filter { !LiveActivityDiff.isOverdue($0, now: current) }
        let own = actual.filter { $0.key == primary }
        currentLiveActivity = own.first { !$0.isPending } ?? own.min { $0.start < $1.start }
        pendingActivityPickups = Set(actual.filter(\.isPending).map { PlacedOut(key: $0.key, date: $0.pickupDate) })
        handledPickups = placedOut
            .union(store.shownActivities())
            .union(actual.filter { !$0.isPending }.map { PlacedOut(key: $0.key, date: $0.pickupDate) })

        reserveNotifications = [:]
        // Utan tillstånd rörs inga notiser: `notificationsOn` är kvar, och när tillståndet kommer tillbaka planeras de igen.
        guard status == .authorized else { return }
        // En passerad väntande aktivitet är inget bevis för en visning, men reservnotisen täcker den med riktig tid.
        let finalInput = plannerInput(existing: remainingNow, placedOut: placedOut, activitiesAllowed: systemAllows)
        let final = ReminderPlanner.plan(finalInput)
        // En reserv som redan väntar och ligger framför står kvar, även när ordinarie tid har passerat och planen saknar den.
        let retained = ReminderPlanner.retainable(finalInput)
        let pendingFireDates = await applyNotifications(final.notifications, removing: true, retaining: Set(retained.keys))
        var reserves: [PlacedOut: Date] = [:]
        for notification in final.notifications where notification.title == ReminderPlanner.fallbackTitle {
            reserves[PlacedOut(key: notification.key, date: notification.pickupDate)] = notification.fireDate
        }
        // En kvarlämnad notis kallas reserv bara när aktiviteter är på. Annars är den en ordinarie notis som står kvar efter att
        // tiden ändrats, och raderna ska inte kalla den reserv.
        for (id, entry) in retained where reserves[entry] == nil && settings.liveActivityOn && systemAllows {
            if let fireDate = pendingFireDates[id], fireDate > current { reserves[entry] = fireDate }
        }
        reserveNotifications = reserves
    }

    /// Sparar vad appen vet om en tömnings aktivitet. Pågående är bevis för att den syntes (`shown`) och släcker reservnotisen.
    /// Avslutad eller bortsvept efter starten (`ended`) stoppar bara omstarten: den kan ha tagits bort utan att någon såg den.
    /// Är valet av töms båda listorna, så att samma tömning kan starta när valet slås på igen. Ett skrivfel gör bara att
    /// aktiviteten kan startas igen.
    private func recordShown(_ snapshot: [SystemActivity], now: Date, today: DayDate) {
        guard settings.liveActivityOn else {
            try? store.clearShown()
            try? store.clearEnded()
            return
        }
        let candidates = snapshot.filter { !removedActivityIds.contains($0.activity.id) }
        let shown = candidates.filter { $0.phase == .active }
        let ended = candidates.filter { ($0.phase == .ended || $0.phase == .dismissed) && $0.activity.start <= now }
        // Även utan nya poster, så att passerade rensas.
        try? store.markShown(shown.map { PlacedOut(key: $0.activity.key, date: $0.activity.pickupDate) }, today: today)
        try? store.markEnded(ended.map { PlacedOut(key: $0.activity.key, date: $0.activity.pickupDate) }, today: today)
    }

    private func plannerInput(existing: [ExistingActivity], placedOut: Set<PlacedOut>, activitiesAllowed: Bool) -> PlannerInput {
        PlannerInput(
            addresses: addresses.map { PlannerAddress(address: $0, schedule: schedules[$0.key]) },
            settings: settings,
            placedOut: placedOut,
            now: now(),
            liveActivitiesAllowed: activitiesAllowed,
            existingActivities: Set(existing.map { PlacedOut(key: $0.key, date: $0.pickupDate) }),
            // En pågående aktivitet syns, och en tidigare visad är sparad. Då behövs ingen reservnotis.
            shownActivities: Set(store.shownActivities()).union(existing.filter { !$0.isPending }.map { PlacedOut(key: $0.key, date: $0.pickupDate) }),
            activityStarts: Dictionary(existing.map { (PlacedOut(key: $0.key, date: $0.pickupDate), $0.start) }, uniquingKeysWith: min)
        )
    }

    private func reminderPlan(existing: [ExistingActivity], placedOut: Set<PlacedOut>, activitiesAllowed: Bool) -> ReminderPlan {
        ReminderPlanner.plan(plannerInput(existing: existing, placedOut: placedOut, activitiesAllowed: activitiesAllowed))
    }

    /// Ändrar bara skillnaden mot de väntande notiserna. Med `removing` falskt läggs de bara in, och ingen tas bort.
    /// Svarar med de väntande notisernas tider efter ändringen, per identifierare.
    @discardableResult
    private func applyNotifications(_ desired: [PlannedNotification], removing: Bool, retaining: Set<String> = []) async -> [String: Date] {
        // Bara notiser som appen själv skapat räknas, även om schemaläggaren skulle lämna fler.
        let pending = await scheduler.pending().filter { NotificationDiff.isOwn(identifier: $0.identifier) }
        let changes = NotificationDiff.diff(
            desired: desired,
            pendingIds: Set(pending.map(\.identifier)),
            pendingFireDates: Dictionary(pending.compactMap { p in p.fireDate.map { (p.identifier, $0) } }, uniquingKeysWith: { first, _ in first }),
            pendingBodies: Dictionary(pending.map { ($0.identifier, $0.body) }, uniquingKeysWith: { first, _ in first }),
            retain: removing ? retaining : [],
            now: now()
        )
        if removing {
            // En adress med påminnelser på men utan läsbart schema behåller sina väntande notiser tills ett schema finns.
            let protected = addresses.filter { $0.notificationsOn && schedules[$0.key]?.response == nil }.map { "\($0.key.fileName)-" }
            // En ersatt notis läggs in med samma identifierare, som ersätter den gamla. Den tas därför inte bort först.
            let replaced = Set(changes.add.map(\.identifier))
            let removals = changes.removeIds.filter { id in
                !replaced.contains(id) && !protected.contains { id.hasPrefix($0) }
            }
            if !removals.isEmpty { await scheduler.cancel(identifiers: removals) }
        }
        let failed = changes.add.isEmpty ? [] : await scheduler.schedule(changes.add)
        reminderError = failed.isEmpty ? nil : "Några påminnelser kunde inte läggas in. Appen försöker igen nästa gång den öppnas."
        var dates = Dictionary(pending.compactMap { p in p.fireDate.map { (p.identifier, $0) } }, uniquingKeysWith: { first, _ in first })
        for id in changes.removeIds where !changes.add.contains(where: { $0.identifier == id }) { dates[id] = nil }
        for notification in changes.add where !failed.contains(notification.identifier) { dates[notification.identifier] = notification.fireDate }
        return dates
    }
}
