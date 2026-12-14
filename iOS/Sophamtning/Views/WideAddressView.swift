import SophamtningDesign
import SophamtningKit
import SwiftUI
import UIKit

/// Den stora vyn för den valda adressen på iPad. Överst hemskärmens kort, sedan meddelandet om adressen, hjälten med nästa
/// tömning, en månadskalender som bläddras en månad i taget och sist kärlen och påminnelser i två kolumner. Vid de största
/// textstorlekarna blir kalendern en lista med de närmaste hämtningsdagarna, och sektionerna står under varandra.
struct WideAddressView: View {
    let model: AppModel
    let key: AddressKey
    let flow: HomeSheetFlow
    /// Huvudadressen, som kortet "Vill du bli påmind?", Live Activity och huvudkortets meddelanden gäller.
    let primary: HomeContent.Entry
    /// Läget som ska finnas kvar när vyn byggs om vid rotation: månaden, Hela schemat och scrollningen.
    let memory: WideDetailMemory
    /// Öppnar en länk från ett meddelande i appens webbvy.
    let onOpenLink: (WebLink) -> Void
    /// Öppnar sökningen, för en adress som källan inte längre känner igen.
    let onSearchAgain: () -> Void

    @State private var sources: [Source]?
    @State private var link: WebLink?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmingRemoval = false
    /// Liggande: true. Marginalen är 40 pt liggande och 32 pt stående.
    @State private var landscape = true
    /// Vyns bredd. Sektionerna står i två kolumner bara när båda får plats, se `twoColumnWidth`.
    @State private var width: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var address: SavedAddress? { model.addresses.first { $0.key == key } }

    var body: some View {
        Group {
            if let address {
                content(for: address)
            } else {
                Color.clear
            }
        }
        .background(Color.Theme.bg.ignoresSafeArea())
        // Vyn har inga egna textfält. Tangentbordet för ett ark ändrar inte marginalen eller layouten bakom arket.
        .ignoresSafeArea(.keyboard)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { landscape = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Systemets fält: adressens namn som stor rubrik och ···, som i adressvyn.
        .navigationTitle(address?.displayName ?? "")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { if let address { ToolbarItem(placement: .primaryAction) { moreMenu(address) } } }
        .task { sources = await model.sourceList() }
        .inAppBrowser(item: $link)
        .navigationDestination(for: WideRoute.self) { route in
            switch route {
            case .fullSchedule: FullScheduleView(model: model, key: key, onSearchAgain: onSearchAgain)
            }
        }
        .renameAddressAlert(isPresented: $renaming, name: $newName) { rename() }
        .removeAddressConfirmation(isPresented: $confirmingRemoval) { remove() }
    }

    private var margin: CGFloat { landscape ? 40 : 32 }
    /// Minsta bredd för innehållet med två kolumner. Smalare, som stående med sidopanelen framme, blir kärlens datum
    /// för trånga och bryts mitt i ordet, så sektionerna står under varandra.
    private static let twoColumnWidth: CGFloat = 720
    private static let spacing: CGFloat = 24

    // MARK: Innehåll

    private func content(for address: SavedAddress) -> some View {
        let detail = AddressDetail.make(
            address: address,
            schedule: model.schedule(for: key),
            settings: model.settings,
            sourceName: sources.map { sourceName(address.key.source, in: $0) },
            now: model.currentDate,
            remindersOn: model.missedReminderApplies(to: address),
            reserveAt: model.reserveNotificationDate(for: address),
            household: model.household,
            ownPlacedOut: model.ownPlacedOut,
            silencedPickups: model.householdSilencedPickups
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                AddressLinesView(lines: detail.lines, size: 18, addressStyle: .body)
                    .padding(.bottom, AddressLinesView.bottomSpacing)
                if let error = model.lastStorageError {
                    Button { model.clearStorageError() } label: {
                        MessageCard(style: .warning, icon: "exclamationmark.triangle", title: "Något gick fel", message: "\(error) Tryck för att stänga.")
                    }
                    .buttonStyle(.pressable)
                    .padding(.bottom, 16)
                }
                topNotices(detail)
                // Korten från hemskärmen. Ett kort för en annan adress nämner adressens namn, och knappen gäller den adressen.
                HomeCards(model: model, flow: flow, primaryKey: primary.key, selection: .selected(key), onOpenLink: onOpenLink)
                    .padding(.bottom, Self.spacing - 16)
                primaryNotices(detail)
                // Adressen hittas inte längre, källan svarar inte och liknande. Ett tekniskt fel ser aldrig ut som en saknad adress.
                Group { AddressNoticeView(model: model, notice: detail.notice, onSearchAgain: onSearchAgain) }
                    .transition(.opacity)
                if let note = detail.otherDays {
                    OtherDaysCard(note: note)
                        .padding(.bottom, Self.spacing)
                }
                switch detail.mode {
                case .loading:
                    ScheduleLoadingCard()
                        .transition(.opacity)
                case .unavailable:
                    EmptyView()
                case .noUpcoming:
                    NoUpcomingCard(message: detail.noUpcomingMessage)
                        .transition(.opacity)
                case .schedule:
                    Group { schedule(detail) }
                        .transition(.opacity)
                }
                sections(detail)
                AddressSourceSection(source: key.source, sources: sources, detail: detail, webLink: $link)
            }
            .animation(Motion.transition(reduceMotion: reduceMotion), value: detail.mode)
            .animation(Motion.transition(reduceMotion: reduceMotion), value: detail.notice)
            .padding(.horizontal, margin)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refreshAll(manual: true) }
        // Byggs vyn om vid rotation står sidan kvar ungefär där den var.
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in memory.scrollOffsets[key] = y }
        .onAppear {
            if let y = memory.scrollOffsets[key] { position.scrollTo(y: y) }
        }
        .hardTopEdgeWhenScrolled()
    }

    // MARK: Meddelanden från hemskärmen

    /// Huvudkortets och hemskärmens meddelanden som den valda adressens sektioner inte redan visar, se
    /// `WideLayout.topNotices`. Med en annan adress vald nämner raden för Utställt huvudadressens namn.
    private func notices(_ detail: AddressDetail) -> WideLayout.TopNotices {
        WideLayout.topNotices(
            selected: key,
            primary: primary,
            showsReminders: detail.showsReminders,
            primaryPlaceOutHasContent: primary.household.map(HouseholdPlaceOutRow.hasContent) ?? false,
            liveActivities: model.liveActivitiesSupported
        )
    }

    /// Överst, som på iPhones hemskärm: Påminnelser saknas och Live Activity, före korten.
    @ViewBuilder
    private func topNotices(_ detail: AddressDetail) -> some View {
        let notices = notices(detail)
        if notices.reminderError, let error = model.reminderError {
            MessageCard(style: .warning, icon: "bell.slash", title: "Påminnelser saknas", message: error)
                .padding(.bottom, 16)
        }
        if notices.liveActivity {
            LiveActivityNotices(model: model, edge: .bottom, showsError: true)
                .padding(.bottom, 4)
        }
    }

    /// Efter korten, där huvudkortet står på iPhone: huvudadressens rad för Utställt och rutan om nekade notiser.
    @ViewBuilder
    private func primaryNotices(_ detail: AddressDetail) -> some View {
        let notices = notices(detail)
        if notices.primaryPlaceOut, let line = primary.household {
            VStack(alignment: .leading, spacing: 12) {
                Text(primary.title)
                    .font(.ui(17, weight: .heavy, relativeTo: .headline))
                    .foregroundStyle(Color.Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                HouseholdPlaceOutRow(
                    line: line,
                    onCard: false,
                    onPlaceOut: { Task { await model.placeOut(primary.key) } },
                    onUndo: { Task { await model.undoPlaceOut(primary.key) } }
                )
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.Theme.border))
            .accessibilityElement(children: .contain)
            .padding(.bottom, 16)
        }
        if notices.deniedNotifications {
            DeniedNotificationsNotice()
                .padding(.bottom, 16)
        }
    }

    // MARK: Schema

    @ViewBuilder
    private func schedule(_ detail: AddressDetail) -> some View {
        if let next = detail.next {
            WideHero(pickup: next, deviation: detail.nextDeviation)
        }
        // Ställ ut kärlen eller bocken, för en delad adress.
        if let line = placeOutLine(detail) {
            HouseholdPlaceOutRow(
                line: line,
                onCard: false,
                onPlaceOut: { Task { await model.placeOut(key) } },
                onUndo: { Task { await model.undoPlaceOut(key) } }
            )
            .padding(.top, 16)
        }
        if let warning = detail.nextWarning {
            MessageCard(style: .warning, icon: "exclamationmark.triangle", title: "Varning från källan", message: warning)
                .padding(.top, 12)
        }
        // Månaden sparas per adress i `memory`, och en annan vald adress börjar på innevarande månad.
        WideCalendar(schedule: model.schedule(for: key), now: model.currentDate, detail: detail, offset: memory.monthOffset(for: key))
            .padding(.top, Self.spacing)
        if detail.hasFullSchedule {
            fullScheduleLink
                .padding(.top, 12)
        }
        if let period = detail.schedulePeriod {
            SchedulePeriodView(line: period)
                .padding(.top, 12)
        }
        if let ending = detail.scheduleEnding {
            MessageCard(style: .neutral, icon: "calendar.badge.clock", title: ending.title, message: ending.message)
                .padding(.top, 12)
        }
    }

    private var fullScheduleLink: some View {
        NavigationLink(value: WideRoute.fullSchedule) {
            HStack(spacing: 4) {
                Text("Hela schemat")
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .bold))
                    .accessibilityHidden(true)
            }
            .font(.ui(16, weight: .heavy, relativeTo: .callout))
            .foregroundStyle(Color.Theme.primary)
        }
        .buttonStyle(.pressable)
    }

    /// Raden under hjälten, utan hushållets läge, eller `nil` när den inte har något att visa.
    private func placeOutLine(_ detail: AddressDetail) -> HouseholdLine? {
        guard var line = detail.household else { return nil }
        line.statusText = nil
        return HouseholdPlaceOutRow.hasContent(line) ? line : nil
    }

    // MARK: Sektionerna

    /// Kärlen och kalenderlänken till vänster, påminnelser och hushåll till höger. Har bara en sida något står den ensam i
    /// full bredd, och vid de största textstorlekarna eller i en smal vy står allt under varandra.
    @ViewBuilder
    private func sections(_ detail: AddressDetail) -> some View {
        let leading = detail.mode == .schedule || detail.calendarLink != nil
        let trailing = detail.showsReminders || (model.household.role != .none && model.household.status != .removed)
        if typeSize.isAccessibilitySize || !(leading && trailing) || width - 2 * margin < Self.twoColumnWidth {
            VStack(alignment: .leading, spacing: 0) {
                leadingSections(detail)
                trailingSections(detail)
            }
        } else {
            HStack(alignment: .top, spacing: Self.spacing) {
                VStack(alignment: .leading, spacing: 0) { leadingSections(detail) }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) { trailingSections(detail) }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            // Varje kolumn får sin hela höjd, så att ingen text i korten kortas av.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func leadingSections(_ detail: AddressDetail) -> some View {
        if detail.mode == .schedule {
            AddressBinsSection(title: "Kärlen", bins: detail.bins, entrancePlays: false)
        }
        AddressCalendarLinkSection(detail: detail, webLink: $link)
    }

    @ViewBuilder
    private func trailingSections(_ detail: AddressDetail) -> some View {
        if detail.showsReminders {
            AddressRemindersSection(model: model, key: key, detail: detail)
        }
        AddressHouseholdSection(model: model, key: key, detail: detail)
    }

    // MARK: Meny

    private func moreMenu(_ address: SavedAddress) -> some View {
        Menu {
            Button { newName = address.displayName; renaming = true } label: { Label("Byt namn", systemImage: "pencil") }
            if !address.isPrimary {
                Button { model.clearStorageError(); model.setPrimary(key) } label: { Label("Gör till huvudadress", systemImage: "house") }
            }
            Button(role: .destructive) { confirmingRemoval = true } label: { Label("Ta bort", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Mer")
    }

    private func rename() {
        model.clearStorageError()
        model.rename(key, to: newName)
    }

    /// Valet går till huvudadressen när adressen är borta. Gick borttagningen inte att spara står felet överst.
    private func remove() {
        model.clearStorageError()
        model.remove(key)
    }
}

// MARK: Hjälten

/// Nästa tömning stort: etiketten, nedräkningen och kärlen som chips, i huvudkortets gradient. Till höger står kärlen i
/// fraktionens färg (högst två), som sticker upp från nederkanten och klipps av den. De är dekoration.
private struct WideHero: View {
    let pickup: HomeContent.Pickup
    let deviation: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)

    var body: some View {
        let hero = WideLayout.hero(for: pickup)
        VStack(alignment: .leading, spacing: 0) {
            Text(hero.label)
                .font(.ui(14, weight: .heavy, relativeTo: .caption))
                .tracking(1.4)
                .foregroundStyle(Color.Theme.onPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            countdown(hero)
            if let deviation {
                Text(deviation)
                    .font(.ui(15, weight: .bold, relativeTo: .subheadline))
                    .foregroundStyle(Color.Theme.onPrimary)
                    .padding(.bottom, 8)
            }
            FlowLayout(spacing: 8) {
                ForEach(pickup.fractions) { fraction in
                    FractionChip(id: fraction.id, info: fraction.info)
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, minHeight: 232, alignment: .topLeading)
        .background { if !typeSize.isAccessibilitySize { bins } }
        .background(LinearGradient(colors: [Color.Theme.primary, Color.Theme.brandText], startPoint: .top, endPoint: .bottom))
        .clipShape(Self.shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([hero.accessibilityLabel, deviation].compactMap { $0 }.joined(separator: ". "))
    }

    /// "3 dagar kvar", eller "I dag" och "I morgon" utan enhet. "ca" står först när datumet är uppskattat.
    private func countdown(_ hero: WideLayout.Hero) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 14) { countdownParts(hero) }
            VStack(alignment: .leading, spacing: 0) { countdownParts(hero) }
        }
        .foregroundStyle(Color.Theme.onPrimary)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func countdownParts(_ hero: WideLayout.Hero) -> some View {
        if hero.estimated {
            Text("ca")
                .font(.ui(34, weight: .heavy, relativeTo: .title))
        }
        Text(hero.value)
            .font(.brand(hero.unit == nil ? 72 : 120, weight: .bold, relativeTo: .largeTitle))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // Typsnittets radavstånd är stort i den här storleken. Siffran står tätt mot etiketten och chipsen, som i designen.
            .padding(.vertical, hero.unit == nil ? -4 : -14)
        if let unit = hero.unit {
            Text(unit)
                .font(.ui(34, weight: .heavy, relativeTo: .title))
        }
    }

    /// Ett kärl per fraktion, högst två, och det andra framför det första. Börjar strax efter mitten av kortet.
    private var bins: some View {
        GeometryReader { proxy in
            let width: CGFloat = 250
            let colors = pickup.fractions.prefix(2).map { FractionStyle(id: $0.id, info: $0.info).foreground }
            ZStack(alignment: .topLeading) {
                ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
                    FractionBin(color: color, width: width)
                        .offset(x: CGFloat(index) * 140, y: index == 0 && colors.count > 1 ? 0 : 43)
                }
            }
            .offset(x: proxy.size.width * 0.56, y: 69)
        }
        // Kärlen har samma mättade färger i mörkt läge som i ljust, som i designen.
        .environment(\.colorScheme, .light)
        .accessibilityHidden(true)
    }
}

// MARK: Kalendern

/// Månadskalendern i samma stil som Kalender i iOS: månaden och året, pilar och I dag, veckodagarna och en cell per dag.
/// Hämtningsdagar har en ljus bakgrund och en liten chip per fraktion. En rad är lika hög som den högsta cellen, så att
/// alla kärl syns. Pilarna och ett svep i sidled bläddrar en månad, från innevarande månad fram till månaden med schemats
/// sista datum. Vid de största textstorlekarna, och när cellerna blir för smala för kärlens namn, blir den en lista med
/// samma dagar som Kommande i adressvyn på iPhone, utan bläddring. Resten nås med länken Hela schemat.
private struct WideCalendar: View {
    let schedule: CachedSchedule?
    let now: Date
    /// Adressvyns rader, för avvikelser och varningar under kalendern.
    let detail: AddressDetail
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Kalenderns bredd innanför kanten. Under `gridWidth` ryms inte ett kärls namn i en cell utan att krympas.
    @State private var width: CGFloat = .infinity
    /// Antal månader efter innevarande månad. Sparas utanför vyn, så att månaden finns kvar vid rotation.
    @Binding var offset: Int
    /// Hållet som den nya månaden kommer in från.
    @State private var edge: Edge = .trailing

    private static let cellSpacing: CGFloat = 4
    /// Kortets marginal i sidled.
    private static let cardPadding: CGFloat = 16
    /// Sju celler på minst 88 pt, som rymmer en chip med ikon och namn i full storlek, och mellanrummen.
    private static let gridWidth: CGFloat = 7 * 88 + 6 * cellSpacing

    private var listed: Bool { typeSize.isAccessibilitySize || width < Self.gridWidth }

    /// Kalendern, och under den raderna med avvikelse eller varning, som under Kommande på iPhone.
    var body: some View {
        let range = WideLayout.monthRange(schedule: schedule, now: now)
        // Schemat kan ha blivit kortare sedan bläddringen.
        let shown = min(max(offset, range.lowerBound), range.upperBound)
        let month = WideLayout.calendar(schedule: schedule, now: now, monthOffset: shown)
        let notes = WideLayout.scheduleNotes(detail: detail, month: month, listed: listed)
        let days = WideLayout.listedDays(detail: detail, schedule: schedule, now: now)
        VStack(alignment: .leading, spacing: 12) {
            // Som Kommande på iPhone: utan fler datum än nästa tömning, som står i hjälten, står ingen lista.
            if !(listed && days.isEmpty) {
                card(month: month, range: range, days: days)
            }
            if !notes.isEmpty {
                ScheduleList(rows: notes, shown: true)
            }
        }
        // Bredden mäts här, och inte på kortet, eftersom kortet inte ritas när listan är tom. Då skulle bredden stå kvar
        // och kalendern inte komma tillbaka när fönstret blir bredare.
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * Self.cardPadding } action: { width = $0 }
        // Går dagen över till en ny månad visas den nya innevarande månaden.
        .onChange(of: WideLayout.monthID(now: now)) { offset = 0 }
    }

    private func card(month: WideLayout.CalendarMonth, range: ClosedRange<Int>, days: [WideLayout.CalendarDay]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if listed {
                Text("Kommande")
                    .font(.ui(22, weight: .heavy, relativeTo: .title2))
                    .foregroundStyle(Color.Theme.text)
                    .accessibilityAddTraits(.isHeader)
                list(days)
            } else {
                header(month: month, range: range)
                // Gesten sitter på en behållare som står kvar när månaden byts, och inte på månaden som glider ut. Då
                // finns det bara en gest, och ett nytt svep under övergången bläddrar från den månad som visas nu.
                ZStack {
                    grid(month)
                        .id(month.offset)
                        .transition(reduceMotion ? .opacity : .push(from: edge))
                }
                // Hela ytan tar emot svepet, även mellan cellerna.
                .contentShape(Rectangle())
                // Ett svep i sidled, även med två fingrar på en styrplatta, bläddrar. Ett drag uppåt eller nedåt, och
                // lodrät scrollning med styrplatta eller mus, scrollar sidan som vanligt, även när det börjar på
                // kalendern.
                .gesture(MonthSwipe { translation, velocity in
                    if let step = WideLayout.monthSwipeStep(dx: translation.width, dy: translation.height, velocityX: velocity.width) {
                        page(by: step, in: range)
                    }
                })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 18, leading: Self.cardPadding, bottom: 12, trailing: Self.cardPadding))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.Theme.border))
        // Månaden som glider in syns bara inuti kortet.
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// "November 2026" till vänster, och till höger I dag (bara när en annan månad visas) och pilarna, som i Kalender på
    /// iPad. En pil åt ett håll där det inte finns mer är avstängd.
    private func header(month: WideLayout.CalendarMonth, range: ClosedRange<Int>) -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(month.heading.month)
                    .font(.ui(22, weight: .heavy, relativeTo: .title2))
                    .foregroundStyle(Color.Theme.text)
                Text(month.heading.year)
                    .font(.ui(15, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(Color.Theme.text2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if month.offset != 0 {
                Button { page(to: 0, in: range) } label: {
                    Text("I dag")
                        .font(.ui(15, weight: .heavy, relativeTo: .subheadline))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Color.Theme.primary)
            }
            chevron("chevron.left", label: "Föregående månad", target: month.offset - 1, range: range)
            chevron("chevron.right", label: "Nästa månad", target: month.offset + 1, range: range)
        }
    }

    private func chevron(_ symbol: String, label: String, target: Int, range: ClosedRange<Int>) -> some View {
        Button { page(to: target, in: range) } label: {
            Image(systemName: symbol)
                .font(.system(.body, weight: .semibold))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .tint(Color.Theme.primary)
        .disabled(!range.contains(target))
        .accessibilityLabel(label)
    }

    /// Bläddrar `step` månader från den månad som visas nu.
    private func page(by step: Int, in range: ClosedRange<Int>) {
        page(to: min(max(offset, range.lowerBound), range.upperBound) + step, in: range)
    }

    /// Visar månaden `target` månader efter innevarande, om den finns. Den kommer in från höger framåt och från vänster
    /// bakåt.
    private func page(to target: Int, in range: ClosedRange<Int>) {
        let current = min(max(offset, range.lowerBound), range.upperBound)
        guard target != current, range.contains(target) else { return }
        edge = target > current ? .trailing : .leading
        withAnimation(Motion.transition(reduceMotion: reduceMotion)) { offset = target }
    }

    /// En rad per vecka. Varje rad är lika hög som dagen med flest kärl, och cellerna fyller den. Med `Grid` delades
    /// höjden lika mellan raderna när cellerna fyllde sin rad, och kärlen på en dag med många hamnade utanför cellen.
    private func grid(_ month: WideLayout.CalendarMonth) -> some View {
        VStack(spacing: Self.cellSpacing) {
            if let first = month.weeks.first {
                HStack(spacing: Self.cellSpacing) {
                    ForEach(first) { day in
                        Text(SwedishFormat.shortWeekday(day.date).uppercased())
                            .font(.ui(12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(Color.Theme.text2)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 4)
                            .accessibilityHidden(true)
                    }
                }
            }
            ForEach(month.weeks.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: Self.cellSpacing) {
                    ForEach(month.weeks[index]) { day in
                        CalendarCell(day: day)
                    }
                }
                // Raden får sin idealhöjd, den högsta cellens, och cellerna med `maxHeight: .infinity` fyller den.
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// De närmaste dagarna efter nästa tömning, med datumet och kärlen under varandra, så att inget klipps.
    private func list(_ days: [WideLayout.CalendarDay]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                VStack(alignment: .leading, spacing: 8) {
                    if index > 0 { ResultDivider().padding(.bottom, 4) }
                    Text(WideLayout.listDate(day))
                        .font(.ui(17, weight: .heavy, relativeTo: .headline))
                        .foregroundStyle(Color.Theme.text)
                    FlowLayout(spacing: 8) {
                        ForEach(day.fractions) { fraction in
                            FractionChip(id: fraction.id, info: fraction.info)
                        }
                    }
                    // Som raderna under Kommande på iPhone.
                    if let deviation = day.deviation {
                        Text(deviation)
                            .font(.ui(15, weight: .bold, relativeTo: .subheadline))
                            .foregroundStyle(Color.Theme.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let warning = day.warning {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.ui(15, weight: .bold, relativeTo: .subheadline))
                            .foregroundStyle(Color.Theme.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WideLayout.accessibilityLabel(day))
            }
        }
    }
}

/// Svepet i sidled över kalendern. En UIKit-gest, eftersom en `DragGesture` i en `ScrollView` tar rörelsen från
/// scrollvyn, även som `simultaneousGesture`, så att sidan inte går att scrolla när draget börjar på kalendern. Den här
/// börjar bara när rörelsen är tydligt vågrät (`WideLayout.monthSwipeBegins`), och scrollvyn får alltid sin rörelse.
/// Ett tvåfingersvep i sidled på en styrplatta bläddrar också, som i Kalender. Lodrät scrollning med styrplatta och
/// mushjul går till scrollvyn: styrplattans lodräta rörelse får gesten att misslyckas, och mushjulet (`.discrete`) tas
/// inte emot alls.
private struct MonthSwipe: UIGestureRecognizerRepresentable {
    let onEnd: (CGSize, CGSize) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        // Styrplattans scroll kommer som en kontinuerlig rörelse utan beröring.
        pan.allowedScrollTypesMask = .continuous
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        let translation = recognizer.translation(in: recognizer.view)
        let velocity = recognizer.velocity(in: recognizer.view)
        onEnd(CGSize(width: translation.x, height: translation.y), CGSize(width: velocity.x, height: velocity.y))
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let movement = pan.translation(in: pan.view)
            return WideLayout.monthSwipeBegins(dx: movement.x, dy: movement.y)
        }

        /// Scrollvyn och svepet från skärmens kant hindras aldrig.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// En dag i kalendern. I dag har en fylld cirkel bakom numret, och passerade dagar är nedtonade. En dag utanför den visade
/// månaden står tom, som i Kalender i iOS.
private struct CalendarCell: View {
    let day: WideLayout.CalendarDay

    private var isPickup: Bool { !day.fractions.isEmpty }

    var body: some View {
        if day.inMonth {
            content
        } else {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 76)
                .accessibilityHidden(true)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                number
                // En flyttad tömning eller en varning från källan. Texten står under kalendern och i VoiceOvers etikett.
                if WideLayout.hasNote(day) {
                    Spacer(minLength: 0)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(Color.Theme.warn)
                }
            }
            ForEach(day.fractions) { fraction in
                FractionCalendarChip(id: fraction.id, info: fraction.info)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity, alignment: .topLeading)
        .background(isPickup ? Color.Theme.surface2 : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        // Dagar utan hämtning och som inte är i dag läses inte upp, så att VoiceOver går direkt mellan hämtningsdagarna.
        // Dagen är ett enda element utan barn. Med `.accessibilityElement(children: .ignore)` fanns chipsen, ikonerna
        // och siffrorna kvar som egna element under cellen, och när de låg under navigeringsfältet längst ned på sidan
        // blev tillgänglighetsgranskningen inte klar i tid (kontrasten tillsammans med de andra kontrollerna).
        .accessibilityRepresentation {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(WideLayout.accessibilityLabel(day))
        }
        .accessibilityHidden(!isPickup && !day.isToday)
    }

    @ViewBuilder
    private var number: some View {
        let text = Text(WideLayout.cellLabel(day))
            .font(.ui(15, weight: isPickup || day.isToday ? .bold : .medium, relativeTo: .subheadline))
        if day.isToday {
            text
                .foregroundStyle(Color.Theme.onPrimary)
                .frame(minWidth: 28, minHeight: 28)
                .padding(.horizontal, isPickup && day.estimated ? 6 : 0)
                .background(Color.Theme.primary, in: Capsule())
        } else {
            text
                .foregroundStyle(day.isPast ? Color.Theme.text2.opacity(0.5) : Color.Theme.text)
                .padding(.leading, 2)
        }
    }
}
