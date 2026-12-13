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

    /// En månadsvy med veckor från måndag till söndag.
    public struct CalendarMonth: Equatable, Sendable {
        /// Månaden för i dag i versaler, "NOVEMBER".
        public let title: String
        public let weeks: [[CalendarDay]]
    }

    public struct CalendarDay: Equatable, Sendable, Identifiable {
        public let date: DayDate
        /// Dagens nummer, med månadens korta namn när en ny månad börjar: "1 dec".
        public let label: String
        public let isPast: Bool
        public let isToday: Bool
        /// Datumet är uppskattat och visas som "ca".
        public let estimated: Bool
        public let fractions: [HomeContent.FractionItem]

        public var id: DayDate { date }
    }

    /// `weeks` veckor från måndagen i veckan som innehåller i dag, räknat i `Europe/Stockholm`. Hämtningar läggs på sina
    /// datum ur schemat. Två händelser samma dag slås ihop utan dubbletter, och datumet är uppskattat om någon av dem är det.
    /// Utan schema blir dagarna tomma.
    public static func calendar(schedule: CachedSchedule?, now: Date, weeks: Int) -> CalendarMonth {
        let today = StockholmClock.today(now: now)
        let calendar = StockholmClock.calendar
        // Calendar.weekday: 1 är söndag, 2 är måndag.
        let weekday = calendar.component(.weekday, from: StockholmClock.date(on: today, minutes: 12 * 60))
        let start = today.adding(days: -((weekday + 5) % 7))

        var merged: [DayDate: (fractions: [String], estimated: Bool)] = [:]
        for event in schedule?.response?.events ?? [] {
            var entry = merged[event.date] ?? ([], false)
            for id in event.fractions where !entry.fractions.contains(id) { entry.fractions.append(id) }
            entry.estimated = entry.estimated || event.estimated
            merged[event.date] = entry
        }
        let infos = schedule?.response?.fractions ?? [:]

        let rows = (0..<max(weeks, 0)).map { week in
            (0..<7).map { offset -> CalendarDay in
                let date = start.adding(days: week * 7 + offset)
                let entry = merged[date]
                return CalendarDay(
                    date: date,
                    label: date.day == 1 ? SwedishFormat.dayMonth(date) : SwedishFormat.dayNumber(date),
                    isPast: date < today,
                    isToday: date == today,
                    estimated: entry?.estimated ?? false,
                    fractions: (entry?.fractions ?? []).map {
                        HomeContent.FractionItem(id: $0, info: ScheduleLogic.displayInfo(for: $0, in: infos))
                    }
                )
            }
        }
        return CalendarMonth(title: SwedishFormat.monthName(today).uppercased(), weeks: rows)
    }
}
