import Foundation

/// Logiken bakom den breda layouten (iPad): vilken adress som är vald och kalendern för den valda adressen.
/// Som `HomeContent` räknas allt lokalt i `Europe/Stockholm`, och sparade `daysUntil`, `isToday` och `text` används aldrig.
public enum WideLayout {
    /// Valet när inget är gjort: huvudadressen, annars den första, annars `nil`.
    public static func initialSelection(addresses: [SavedAddress]) -> AddressKey? {
        (addresses.first(where: \.isPrimary) ?? addresses.first)?.key
    }

    /// Behåller valet om adressen finns kvar, annars huvudadressen. Valet följer alltså adressen och inte
    /// huvudadressen, så att det stannar kvar när huvudadressen byts.
    public static func validSelection(_ selected: AddressKey?, addresses: [SavedAddress]) -> AddressKey? {
        if let selected, addresses.contains(where: { $0.key == selected }) { return selected }
        return initialSelection(addresses: addresses)
    }

    /// Adressens namn på ett kort, som bara behövs när kortet inte gäller den valda adressen.
    public static func cardAddressName(for key: AddressKey, selected: AddressKey?, addresses: [SavedAddress]) -> String? {
        guard key != selected else { return nil }
        return addresses.first(where: { $0.key == key })?.displayName
    }

    /// Kortets rubrik med adressens namn först, "Stugan: Välj område igen", när kortet gäller en annan adress än den valda.
    public static func cardTitle(_ title: String, addressName: String?) -> String {
        guard let addressName, !addressName.isEmpty else { return title }
        return "\(addressName): \(title)"
    }

    /// Nyckeln som den valda adressen sparas under i scenen. Den används bara för att känna igen adressen igen, och
    /// tolkas aldrig.
    public static func storageID(for key: AddressKey) -> String {
        key.fileName
    }

    /// Den sparade adressen med nyckeln från `storageID(for:)`, annars `initialSelection`. En adress som har tagits bort
    /// ger alltså huvudadressen, och aldrig ett tomt val när det finns adresser.
    public static func restoredSelection(storageID: String, addresses: [SavedAddress]) -> AddressKey? {
        let stored = addresses.first { !storageID.isEmpty && Self.storageID(for: $0.key) == storageID }?.key
        return validSelection(stored, addresses: addresses)
    }

    /// Datumkolumnen i sidopanelens rad: veckodagen kort i versaler och dagens nummer, "MÅN" och "9".
    public struct SidebarDate: Equatable, Sendable {
        public let weekday: String
        public let day: String

        public init(weekday: String, day: String) {
            self.weekday = weekday
            self.day = day
        }
    }

    /// Datumkolumnen för nästa tömning, räknad ur schemat i `Europe/Stockholm`. Utan kommande tömning finns ingen.
    public static func sidebarDate(for status: HomeContent.Status) -> SidebarDate? {
        guard case .upcoming(let pickup) = status else { return nil }
        return SidebarDate(weekday: SwedishFormat.shortWeekday(pickup.date).uppercased(), day: SwedishFormat.dayNumber(pickup.date))
    }

    /// Sidopanelens korta rad: bara hur långt det är kvar till nästa tömning, "I morgon", "Om 15 dagar", och "ca i morgon"
    /// när den är uppskattad, räknat i `Europe/Stockholm` ur schemat. Utan kommande tömning står hemskärmens text, så att
    /// ett tekniskt fel aldrig ser ut som att adressen saknas.
    public static func sidebarWhen(for entry: HomeContent.Entry) -> String {
        guard case .upcoming(let pickup) = entry.status else { return entry.summary }
        let relative = SwedishFormat.relative(days: pickup.daysUntil)
        return pickup.estimated ? SwedishFormat.estimated(relative, true) : relative.prefix(1).uppercased() + relative.dropFirst()
    }

    /// Påminnelsen för sidopanelens rad, som VoiceOver läser (raden visar den inte), som på hemskärmen: radens påminnelse för en övrig adress, och för huvudadressen
    /// raden i huvudkortets fot, eller "Notiser är avstängda i iOS" när kortet visar rutan om nekade notiser.
    public static func sidebarReminder(for entry: HomeContent.Entry) -> HomeContent.RowReminder? {
        if let row = entry.rowReminder { return row }
        guard let reminder = entry.reminder else { return nil }
        if reminder.showsDeniedNotice { return .denied }
        return reminder.line.map { .scheduled($0) }
    }

    /// Hela raden för VoiceOver: adressen och nästa tömning, delningen, "Utställt av …" och påminnelsen. Raden visar
    /// färre delar, men VoiceOver läser allt.
    public static func sidebarAccessibilityLabel(for entry: HomeContent.Entry) -> String {
        [entry.accessibilityLabel, entry.household?.sharedText, entry.household?.placedOutText, sidebarReminder(for: entry)?.text]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    /// Meddelandena överst i den stora vyn som på iPhone står på hemskärmen eller i huvudkortet. De visas överst när
    /// den valda adressens vy inte redan visar dem, så att inget saknas och inget står två gånger.
    public struct TopNotices: Equatable, Sendable {
        /// "Påminnelser saknas". Annars står det i sektionen Påminnelser.
        public let reminderError: Bool
        /// "Live Activities är avstängda" och "Live Activity saknas". Annars står de i huvudadressens sektion Påminnelser.
        public let liveActivity: Bool
        /// Notiser är avstängda i iOS, med Öppna Inställningar, när huvudadressens påminnelse är på.
        public let deniedNotifications: Bool
        /// Huvudadressens rad för Utställt, med adressens namn, när en annan adress är vald.
        public let primaryPlaceOut: Bool

        public init(reminderError: Bool, liveActivity: Bool, deniedNotifications: Bool, primaryPlaceOut: Bool) {
            self.reminderError = reminderError
            self.liveActivity = liveActivity
            self.deniedNotifications = deniedNotifications
            self.primaryPlaceOut = primaryPlaceOut
        }
    }

    /// `showsReminders` är den valda adressens `AddressDetail.showsReminders`. `primaryPlaceOutHasContent` säger om
    /// huvudkortets rad för Utställt har något att visa. `liveActivities` är falskt där appen saknar Live Activities, som
    /// på Mac.
    public static func topNotices(selected: AddressKey, primary: HomeContent.Entry, showsReminders: Bool, primaryPlaceOutHasContent: Bool, liveActivities: Bool = true) -> TopNotices {
        let primarySelected = selected == primary.key
        return TopNotices(
            reminderError: !showsReminders,
            liveActivity: liveActivities && !(primarySelected && showsReminders),
            deniedNotifications: !showsReminders && primary.reminder?.showsDeniedNotice == true,
            primaryPlaceOut: !primarySelected && primaryPlaceOutHasContent
        )
    }

    /// En månad i kalendern, med hela veckor från måndag till söndag.
    public struct CalendarMonth: Equatable, Sendable {
        /// Månadens namn och året, "November" och "2026".
        public let heading: CalendarHeading
        /// Antal månader efter innevarande månad, 0 för den.
        public let offset: Int
        /// Veckorna som månaden ligger i, fyra till sex. Dagarna före och efter månaden har `inMonth` falskt.
        public let weeks: [[CalendarDay]]
    }

    public struct CalendarDay: Equatable, Sendable, Identifiable {
        public let date: DayDate
        /// Dagens nummer, "9".
        public let label: String
        /// Dagen hör till den visade månaden. Andra dagar står tomma, utan kärl och markering, som i Kalender i iOS.
        /// Deras hämtningar syns när den månaden visas.
        public let inMonth: Bool
        public let isPast: Bool
        public let isToday: Bool
        /// Datumet är uppskattat och visas som "ca".
        public let estimated: Bool
        public let fractions: [HomeContent.FractionItem]
        /// "Flyttad från mån 16 nov", eller källans orsak, som under Kommande på iPhone.
        public let deviation: String?
        /// Källans varning för dagen. Flera varningar samma dag står efter varandra.
        public let warning: String?

        public var id: DayDate { date }
    }

    /// Månaden `monthOffset` månader efter innevarande månad, räknat i `Europe/Stockholm`, med veckorna från måndagen
    /// på eller före den första till söndagen på eller efter den sista. Hämtningar läggs på sina datum ur schemat. Två
    /// händelser samma dag slås ihop utan dubbletter, och datumet är uppskattat om någon av dem är det. Avvikelse och
    /// varning följer med som i adressvyns rader, så att ingen tappas. Utan schema blir dagarna tomma.
    public static func calendar(schedule: CachedSchedule?, now: Date, monthOffset: Int) -> CalendarMonth {
        let today = StockholmClock.today(now: now)
        let first = firstOfMonth(monthIndex(today) + monthOffset)
        let next = firstOfMonth(monthIndex(today) + monthOffset + 1)
        let start = first.adding(days: -weekdayIndex(first))
        let end = next.adding(days: -1)
        let stop = end.adding(days: 6 - weekdayIndex(end))

        let merged = mergedEvents(schedule)
        let infos = schedule?.response?.fractions ?? [:]
        var weeks: [[CalendarDay]] = []
        var date = start
        while date <= stop {
            weeks.append((0..<7).map { offset in
                let day = date.adding(days: offset)
                let inMonth = day >= first && day < next
                return calendarDay(day, entry: inMonth ? merged[day] : nil, inMonth: inMonth, today: today, infos: infos)
            })
            date = date.adding(days: 7)
        }
        let month = SwedishFormat.monthName(first)
        return CalendarMonth(
            heading: CalendarHeading(month: month.prefix(1).uppercased() + month.dropFirst(), year: String(first.year)),
            offset: monthOffset,
            weeks: weeks
        )
    }

    /// Månaderna som går att bläddra till: från innevarande månad (0) fram till månaden med schemats sista datum.
    /// Bakåt finns inget, eftersom appen bara har kommande tömningar. Utan kommande datum bara innevarande månad.
    public static func monthRange(schedule: CachedSchedule?, now: Date) -> ClosedRange<Int> {
        let today = StockholmClock.today(now: now)
        guard let last = schedule?.response?.events.map(\.date).max() else { return 0...0 }
        return 0...max(monthIndex(last) - monthIndex(today), 0)
    }

    /// Innevarande månad i `Europe/Stockholm` som ett tal, som ändras när dagen går över till en ny månad. Används bara
    /// för att känna igen månadsbytet.
    public static func monthID(now: Date) -> Int {
        monthIndex(StockholmClock.today(now: now))
    }

    /// Dagarna i listan som ersätter kalendern vid de största textstorlekarna och i en smal vy: samma datum som under
    /// Kommande i adressvyn på iPhone (`AddressDetail.upcoming`), alltså de närmaste efter nästa tömning, som står i
    /// hjälten. Resten nås med länken Hela schemat. Kärlen, "ca", avvikelsen och varningen räknas ur schemat som i
    /// kalendern.
    public static func listedDays(detail: AddressDetail, schedule: CachedSchedule?, now: Date) -> [CalendarDay] {
        let today = StockholmClock.today(now: now)
        let merged = mergedEvents(schedule)
        let infos = schedule?.response?.fractions ?? [:]
        return detail.upcoming.map { calendarDay($0.date, entry: merged[$0.date], inMonth: true, today: today, infos: infos) }
    }

    // MARK: Svep i kalendern
    //
    // Rörelsen tas emot som vanliga tal och inte som `CGSize`. Paketet importerar bara Foundation, och i release-bygget
    // kraschar kompilatorn när appen läser in en funktion här som använder `CGSize` (CGSize.width hittas inte).

    /// Hur mycket större den vågräta rörelsen måste vara än den lodräta.
    private static let swipeRatio: Double = 1.5
    /// Så långt ett svep måste gå för att byta månad, om det inte är en snabb snärt.
    private static let swipeDistance: Double = 60
    /// Hastigheten (pt/s) som byter månad även efter ett kort svep.
    private static let swipeVelocity: Double = 500

    /// Svepet i sidled börjar bara när rörelsen är tydligt vågrät. Annars får sidan rörelsen och scrollar som vanligt.
    public static func monthSwipeBegins(dx: Double, dy: Double) -> Bool {
        dx != 0 && abs(dx) > abs(dy) * swipeRatio
    }

    /// Månaderna att bläddra när svepet släpps: 1 åt vänster (nästa månad), -1 åt höger (föregående), som i Kalender,
    /// eller `nil`. Svepet måste vara mest vågrätt och gå långt nog, eller vara en snabb snärt. En snärt åt andra hållet
    /// i slutet ångrar.
    public static func monthSwipeStep(dx: Double, dy: Double, velocityX: Double) -> Int? {
        guard abs(dx) > abs(dy) * swipeRatio else { return nil }
        let far = abs(dx) > swipeDistance && !(abs(velocityX) > swipeVelocity && velocityX.sign != dx.sign)
        let flick = abs(velocityX) > swipeVelocity && velocityX.sign == dx.sign
        guard far || flick else { return nil }
        return dx < 0 ? 1 : -1
    }

    private typealias MergedEvent = (fractions: [String], estimated: Bool, deviation: Deviation?, warnings: [String])

    private static func mergedEvents(_ schedule: CachedSchedule?) -> [DayDate: MergedEvent] {
        var merged: [DayDate: MergedEvent] = [:]
        for event in schedule?.response?.events ?? [] {
            var entry = merged[event.date] ?? ([], false, nil, [])
            for id in event.fractions where !entry.fractions.contains(id) { entry.fractions.append(id) }
            entry.estimated = entry.estimated || event.estimated
            entry.deviation = entry.deviation ?? event.deviation
            if let warning = event.warning?.trimmedNonEmpty, !entry.warnings.contains(warning) { entry.warnings.append(warning) }
            merged[event.date] = entry
        }
        return merged
    }

    private static func calendarDay(_ date: DayDate, entry: MergedEvent?, inMonth: Bool, today: DayDate, infos: [String: FractionInfo]) -> CalendarDay {
        let upcomingPickup = date >= today && !(entry?.fractions.isEmpty ?? true)
        return CalendarDay(
            date: date,
            label: SwedishFormat.dayNumber(date),
            inMonth: inMonth,
            isPast: date < today,
            isToday: date == today,
            estimated: entry?.estimated ?? false,
            fractions: (entry?.fractions ?? []).map {
                HomeContent.FractionItem(id: $0, info: ScheduleLogic.displayInfo(for: $0, in: infos))
            },
            // Bara på kommande hämtningsdagar, som adressvyns rader.
            deviation: upcomingPickup ? entry?.deviation.flatMap(AddressDetail.deviationText) : nil,
            warning: upcomingPickup && !(entry?.warnings.isEmpty ?? true) ? entry?.warnings.joined(separator: " ") : nil
        )
    }

    /// Månaden som antal månader sedan år 0, så att månader kan räknas över årsskiften.
    private static func monthIndex(_ date: DayDate) -> Int {
        date.year * 12 + date.month - 1
    }

    private static func firstOfMonth(_ index: Int) -> DayDate {
        DayDate(year: index / 12, month: index % 12 + 1, day: 1)
    }

    /// 0 för måndag till 6 för söndag, i `Europe/Stockholm`.
    private static func weekdayIndex(_ date: DayDate) -> Int {
        // Calendar.weekday: 1 är söndag, 2 är måndag.
        let weekday = StockholmClock.calendar.component(.weekday, from: StockholmClock.date(on: date, minutes: 12 * 60))
        return (weekday + 5) % 7
    }

    // MARK: Hjälten

    /// Hjälten i den stora vyn: etiketten, nedräkningen och om datumet är uppskattat.
    public struct Hero: Equatable, Sendable {
        /// "NÄSTA TÖMNING · MÅNDAG 9 NOVEMBER", med "CA" före datumet när det är uppskattat.
        public let label: String
        /// "3", eller "I dag" och "I morgon", som visas utan enhet. Gement "i dag" efter "ca".
        public let value: String
        /// "dagar kvar", eller `nil` för "I dag" och "I morgon".
        public let unit: String?
        /// Datumet är uppskattat, och "ca" står före nedräkningen.
        public let estimated: Bool
        /// Allt i ett för VoiceOver: "Nästa tömning. Ca om 3 dagar. Ca måndag 9 november. Restavfall, Matavfall".
        public let accessibilityLabel: String
    }

    /// Hjälten för nästa tömning, räknad ur schemat. Dagar kvar kommer från `HomeContent.Pickup`, som räknar dem i
    /// `Europe/Stockholm`, och aldrig från sparade fält. Står "ca" först skrivs "i dag" och "i morgon" med gemen, som
    /// "Ca i dag" på iPhone.
    public static func hero(for pickup: HomeContent.Pickup) -> Hero {
        let date = SwedishFormat.estimated(SwedishFormat.longDate(pickup.date, capitalized: false), pickup.estimated)
        let value: String
        let unit: String?
        switch pickup.daysUntil {
        case 0, 1:
            let relative = SwedishFormat.relative(days: pickup.daysUntil)
            (value, unit) = (pickup.estimated ? relative : relative.prefix(1).uppercased() + relative.dropFirst(), nil)
        default: (value, unit) = (String(pickup.daysUntil), "dagar kvar")
        }
        return Hero(
            label: "NÄSTA TÖMNING · \(date.uppercased())",
            value: value,
            unit: unit,
            estimated: pickup.estimated,
            accessibilityLabel: pickup.accessibilityLabel
        )
    }

    // MARK: Kalendern

    /// Kalenderns rubrik: månadens namn, "November", och året, "2026".
    public struct CalendarHeading: Equatable, Sendable {
        public let month: String
        public let year: String

        public init(month: String, year: String) {
            self.month = month
            self.year = year
        }
    }

    /// Dagens text i cellen, "9", "1 dec", och "ca 12" när datumet är uppskattat.
    public static func cellLabel(_ day: CalendarDay) -> String {
        SwedishFormat.estimated(day.label, day.estimated && !day.fractions.isEmpty)
    }

    /// Dagen för VoiceOver: "I dag, fredag 6 november", "Ca måndag 9 november. Restavfall, Matavfall", och sist
    /// avvikelsen och varningen: "Måndag 16 november. Restavfall. Flyttad från sön 15 nov".
    public static func accessibilityLabel(_ day: CalendarDay) -> String {
        var date = SwedishFormat.estimated(SwedishFormat.longDate(day.date, capitalized: false), day.estimated && !day.fractions.isEmpty)
        if day.isToday { date = "i dag, \(date)" }
        let text = date.prefix(1).uppercased() + date.dropFirst()
        let fractions = day.fractions.map(\.info.name).joined(separator: ", ")
        return ([text, fractions, day.deviation, day.warning].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: ". ")
    }

    /// Dagen har en avvikelse eller en varning från källan, och cellen får en markering.
    public static func hasNote(_ day: CalendarDay) -> Bool {
        day.deviation != nil || day.warning != nil
    }

    /// Raderna med avvikelse eller varning som står under kalendern, så att inget från adressvyns "Kommande" tappas på
    /// iPad. Nästa tömning står redan i hjälten och tas inte med. Med är varje sådan dag i den visade månaden, och de
    /// datum som "Kommande" visar på iPhone, även när de ligger i en annan månad. `listed` är sant när kalendern är en
    /// lista med samma dagar som "Kommande", som redan visar texterna, och då står inget under den.
    public static func scheduleNotes(detail: AddressDetail, month: CalendarMonth, listed: Bool) -> [AddressDetail.Row] {
        guard !listed else { return [] }
        let shown = Set(month.weeks.joined().filter(\.inMonth).map(\.date))
        let shownOnPhone = Set(detail.upcoming.map(\.date))
        return detail.rows.filter { row in
            guard row.date != detail.next?.date, row.deviation != nil || row.warning != nil else { return false }
            return shown.contains(row.date) || shownOnPhone.contains(row.date)
        }
    }

    /// Datumet i listan, "Mån 9 nov", och "ca mån 9 nov" när det är uppskattat.
    public static func listDate(_ day: CalendarDay) -> String {
        day.estimated ? "ca \(SwedishFormat.shortDate(day.date).lowercased())" : SwedishFormat.shortDate(day.date)
    }
}
