import SophamtningDesign
import SophamtningKit
import SwiftUI

/// Hemskärmen i bred layout (iPad), som Väder-appen: adresserna i en sidopanel och den valda adressen bredvid. Utan
/// adresser visas det tomma läget och en grön panel om appen, utan delat fönster.
struct WideHomeView: View {
    let model: AppModel
    let entrance: StartEntrance
    let onEntranceFinished: () -> Void
    /// Den valda adressen i scenen, som `WideLayout.storageID`. Överlever bytet mellan smal och bred bredd.
    @Binding var storedSelection: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AddressKey?
    @State private var flow = HomeSheetFlow()
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    /// Fönstret är bredare än högt. Då står sidopanelen bredvid den stora vyn, annars över den.
    @State private var landscape = true
    /// Adressen som står öppen efter ett svep. Bara en åt gången, och scrollning stänger den.
    @State private var openRow: AddressKey?
    /// En länk från ett meddelande, som visas i appens webbvy.
    @State private var messageLink: WebLink?
    /// Den stora vyns läge för den valda adressen, som finns kvar när det delade fönstret byggs om vid rotation.
    @State private var detailMemory = WideDetailMemory()

    /// `restoresSelection` är falskt vid start, och då väljs huvudadressen. Annars återställs valet från scenen.
    init(model: AppModel, entrance: StartEntrance, onEntranceFinished: @escaping () -> Void, storedSelection: Binding<String>, restoresSelection: Bool) {
        self.model = model
        self.entrance = entrance
        self.onEntranceFinished = onEntranceFinished
        _storedSelection = storedSelection
        _selection = State(initialValue: restoresSelection
            ? WideLayout.restoredSelection(storageID: storedSelection.wrappedValue, addresses: model.addresses)
            : WideLayout.initialSelection(addresses: model.addresses))
    }

    private var content: HomeContent {
        HomeContent.make(
            addresses: model.addresses,
            schedules: model.cachedSchedules,
            settings: model.settings,
            now: model.currentDate,
            remindersAllowed: model.notificationAuthorization == .authorized,
            remindersDenied: model.notificationAuthorization == .denied,
            liveActivity: model.currentLiveActivity,
            liveActivitiesEnabled: model.liveActivitiesEnabled,
            liveActivityError: model.liveActivityError,
            missedReminder: model.addresses.first(where: \.isPrimary).flatMap { model.missedReminderText(for: $0) },
            reserveAt: model.addresses.first(where: \.isPrimary).flatMap { model.reserveNotificationDate(for: $0) },
            household: model.household,
            ownPlacedOut: model.ownPlacedOut,
            silencedPickups: model.householdSilencedPickups
        )
    }

    var body: some View {
        let content = content
        Group {
            if let primary = content.primary {
                split(primary: primary, others: content.others)
            } else {
                WideEmptyHome(model: model, entrance: entrance, flow: flow)
            }
        }
        // Hemskärmen har inga egna textfält. Tangentbordet hör till ett ark, och inget bakom arket flyttar sig när det visas.
        .ignoresSafeArea(.keyboard)
        .homeLifecycle(model: model)
        // Valet följer adressen. Tas den bort, här eller av någon i hushållet, går valet till huvudadressen.
        .onChange(of: model.addresses) { _, addresses in
            selection = WideLayout.validSelection(selection, addresses: addresses)
        }
        .onChange(of: selection, initial: true) { old, key in
            storedSelection = key.map(WideLayout.storageID(for:)) ?? ""
            // Adressen som lämnas börjar överst och på innevarande månad nästa gång den väljs.
            if let old, old != key { detailMemory.forget(old) }
        }
        .onChange(of: scenePhase) { openRow = nil }
        .task(id: entrance.begin) {
            // Starten är klar när de sista delarna i tomt läge har kommit in. Den breda layouten har inget kalenderblad.
            guard entrance.begin != nil else { return }
            guard (try? await Task.sleep(for: .seconds(EntranceTimeline.flipDelay(cardIndex: Self.lastEntranceIndex, reduceMotion: reduceMotion)))) != nil else { return }
            onEntranceFinished()
        }
        .homeSheets(model: model, flow: flow)
        .inAppBrowser(item: $messageLink)
    }

    /// Den sista delen i det tomma lägets inträde, raden om att appen är inofficiell.
    private static let lastEntranceIndex = 5

    // MARK: Delat fönster

    private func split(primary: HomeContent.Entry, others: [HomeContent.Entry]) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar(entries: [primary] + others)
                .navigationTitle("Sophämtning")
                .navigationBarTitleDisplayMode(.large)
                .toolbar { sidebarToolbar }
                .navigationSplitViewColumnWidth(Self.sidebarWidth)
        } detail: {
            detail(primary: primary)
        }
        .navigationSplitViewStyle(SidebarSplitStyle(overlays: !landscape))
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { wide in
            landscape = wide
            // Liggande står sidopanelen framme, och stående är den infälld tills den sveps fram, som i Väder.
            columnVisibility = wide ? .all : .automatic
        }
    }

    private static let sidebarWidth: CGFloat = 340

    private func sidebar(entries: [HomeContent.Entry]) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(entries) { entry in
                    AddressQuickActions(model: model, key: entry.key, cornerRadius: SidebarRow.cornerRadius, openRow: $openRow) {
                        Button { select(entry.key) } label: {
                            SidebarRow(entry: entry, selected: entry.key == selection)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(entry.key == selection ? .isSelected : [])
                    }
                    // En adress som blir huvudadress får ett eget svep, så att inget läge följer med.
                    .id(entry.key)
                }
            }
            // Sidopanelen i iOS 26 står som en egen yta med marginal runt, så raderna behöver bara lite egen marginal.
            .padding(.horizontal, 8)
            .padding(.bottom, 24)
            .closesOpenSwipeRow($openRow)
        }
        .refreshable { await model.refreshAll(manual: true) }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { openRow = nil }
        }
        .background(Color.Theme.surface.ignoresSafeArea())
    }

    /// Lägg till, Hushåll och Inställningar, var för sig. Arken öppnas som formulärblad i mitten.
    @ToolbarContentBuilder
    private var sidebarToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { toolbarTapped { flow.sheet = .household } } label: { Label("Hushåll", systemImage: "person.2") }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button { toolbarTapped { flow.sheet = .settings } } label: { Label("Inställningar", systemImage: "gearshape") }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button { toolbarTapped { flow.sheet = .add } } label: { Label("Lägg till", systemImage: "plus") }
        }
    }

    /// Står en rad öppen efter ett svep stänger trycket bara raden, som ett tryck någon annanstans på skärmen.
    private func toolbarTapped(_ action: () -> Void) {
        if openRow != nil {
            openRow = nil
        } else {
            action()
        }
    }

    /// Väljer adressen. Står sidopanelen över den stora vyn (stående) fälls den in igen, som i Väder.
    private func select(_ key: AddressKey) {
        if openRow != nil {
            openRow = nil
            return
        }
        selection = key
        columnVisibility = .automatic
    }

    // MARK: Den valda adressen

    @ViewBuilder
    private func detail(primary: HomeContent.Entry) -> some View {
        if let key = selection, model.addresses.contains(where: { $0.key == key }) {
            // Vägen sparas utanför vyn. Vid rotation byter sidopanelen stil, och då byggs det delade fönstret om, men ett
            // öppet Hela schemat står kvar.
            NavigationStack(path: detailMemory.path(for: key)) {
                selectedAddress(key, primary: primary)
            }
            // En ny vald adress börjar överst, utan något läge från den förra.
            .id(key)
        } else {
            // Bara ett ögonblick: valet rättas när adresserna ändras.
            Color.Theme.bg.ignoresSafeArea()
        }
    }

    /// Den valda adressen, med hemskärmens kort överst. Ett kort för en annan adress nämner adressens namn.
    /// Det här är det enda stället som visar den valda adressen.
    private func selectedAddress(_ key: AddressKey, primary: HomeContent.Entry) -> some View {
        WideAddressView(
            model: model,
            key: key,
            flow: flow,
            primary: primary,
            memory: detailMemory,
            onOpenLink: { messageLink = $0 },
            onSearchAgain: { flow.searchAgain(key, addresses: model.addresses) }
        )
    }
}

// MARK: Den stora vyns läge

/// Vart den stora vyn har navigerats.
enum WideRoute: Hashable {
    case fullSchedule
}

/// Den stora vyns läge per adress: öppna vyer (Hela schemat), den visade månaden och hur långt sidan är scrollad. Vid
/// rotation byter sidopanelen stil (`SidebarSplitStyle`), och då byggs det delade fönstret och den stora vyn om. Läget
/// sparas därför här, utanför vyn, och läses när vyn byggs igen. Läget för en adress glöms när en annan adress väljs.
@Observable
@MainActor
final class WideDetailMemory {
    var paths: [AddressKey: [WideRoute]] = [:]
    var monthOffsets: [AddressKey: Int] = [:]
    /// Sidans `contentOffset.y`. Ändras under scrollning, men läses bara när vyn byggs, så inget ritas om.
    @ObservationIgnored var scrollOffsets: [AddressKey: CGFloat] = [:]

    func path(for key: AddressKey) -> Binding<[WideRoute]> {
        Binding { self.paths[key] ?? [] } set: { self.paths[key] = $0 }
    }

    func monthOffset(for key: AddressKey) -> Binding<Int> {
        Binding { self.monthOffsets[key] ?? 0 } set: { self.monthOffsets[key] = $0 }
    }

    func forget(_ key: AddressKey) {
        paths[key] = nil
        monthOffsets[key] = nil
        scrollOffsets[key] = nil
    }
}

// MARK: Delningen

/// Hur sidopanelen står, som i Väder: liggande bredvid den stora vyn, och stående över den. Över vyn går den att svepa
/// fram från vänsterkanten och bort åt vänster utanför raderna, eller stänga med ett tryck på den nedtonade vyn.
/// Systemets standard (`.automatic`) lägger den bredvid även stående på en 13-tums iPad, och en sidopanel bredvid går
/// varken att svepa bort eller stänga med ett tryck. `.prominentDetail` ensam lägger den över även liggande.
private struct SidebarSplitStyle: NavigationSplitViewStyle {
    /// Stående: sidopanelen glider in över den stora vyn.
    let overlays: Bool

    func makeBody(configuration: Configuration) -> some View {
        if overlays {
            ProminentDetailNavigationSplitViewStyle().makeBody(configuration: configuration)
        } else {
            BalancedNavigationSplitViewStyle().makeBody(configuration: configuration)
        }
    }
}

// MARK: Sidopanelens rad

/// En adress i sidopanelen: veckodag och datum för nästa tömning, namnet, området, hur långt det är kvar, "Utställt av …"
/// när kärlen står ute och kärlen med färg, ikon och kort namn. Raden läses upp som en helhet, med allt som hemskärmens
/// rad säger (även delningen och påminnelsen) och fraktionernas hela namn.
private struct SidebarRow: View {
    let entry: HomeContent.Entry
    let selected: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Datumkolumnens bredd, som växer med siffran.
    @ScaledMetric(relativeTo: .title2) private var dateWidth: CGFloat = 40

    static let cornerRadius: CGFloat = 14

    private var summaryColor: Color {
        switch entry.summaryTone {
        case .date: Color.Theme.brandText
        case .neutral: Color.Theme.text2
        case .warning: Color.Theme.warn
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Med största text står kärlen under texten, och datumkolumnen behövs inte: datumet står i texten.
                VStack(alignment: .leading, spacing: 8) {
                    texts
                    FlowLayout(spacing: 10) { marks }
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    dateColumn
                    texts
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 6) { marks }
                        .padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.Theme.brandSoft : Color.Theme.surface, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WideLayout.sidebarAccessibilityLabel(for: entry))
    }

    /// Veckodagen och dagens nummer, räknade ur schemat. Utan kommande tömning står kolumnen tom.
    private var dateColumn: some View {
        VStack(spacing: 0) {
            if let date = WideLayout.sidebarDate(for: entry.status) {
                Text(date.weekday)
                    .font(.ui(11, weight: .bold, relativeTo: .caption2))
                    .foregroundStyle(Color.Theme.text2)
                Text(date.day)
                    .font(.ui(24, weight: .heavy, relativeTo: .title2))
                    .foregroundStyle(Color.Theme.text)
            }
        }
        .frame(width: dateWidth)
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    /// Namnet, området, hur långt det är kvar och "Utställt av …" när kärlen står ute. Påminnelsen, delningen och fel vid
    /// uppdatering står i den stora vyn, och VoiceOver läser dem i radens etikett. Namnet och området bryts hellre än
    /// kortas av, eftersom tillgänglighetsgranskningen räknar en avkortad text som klippt.
    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title)
                .font(.ui(17, weight: .heavy, relativeTo: .headline))
                .foregroundStyle(Color.Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if !entry.lines.singleLine.isEmpty {
                Text(entry.lines.singleLine)
                    .font(.ui(13, weight: .semibold, relativeTo: .footnote))
                    .foregroundStyle(Color.Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(WideLayout.sidebarWhen(for: entry))
                .font(.ui(14, weight: .heavy, relativeTo: .subheadline))
                .foregroundStyle(summaryColor)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            // Bara raden om att kärlen står ute, utan påminnelsen.
            AddressRowStatus(household: entry.household, reminder: nil)
        }
    }

    /// Kärlen för nästa tömning, med färg, ikon och kort namn.
    @ViewBuilder
    private var marks: some View {
        if case .upcoming(let pickup) = entry.status {
            ForEach(pickup.fractions) { fraction in
                FractionMark(id: fraction.id, info: fraction.info)
            }
        }
    }
}

// MARK: Tomt läge

/// Det tomma läget i bred layout: samma innehåll som på iPhone till vänster (eller överst när stående), och en grön panel
/// om appen till höger (eller nederst).
private struct WideEmptyHome: View {
    let model: AppModel
    let entrance: StartEntrance
    let flow: HomeSheetFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > proxy.size.height {
                HStack(spacing: 0) {
                    NavigationStack {
                        ScrollView {
                            intro
                                .frame(maxWidth: 480)
                                .padding(.horizontal, 80)
                                .padding(.vertical, 24)
                                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
                        }
                        .toolbar { settingsButton }
                        .background(Color.Theme.bg.ignoresSafeArea())
                    }
                    .frame(width: 640)
                    WideIntroPanel(stacked: false)
                        .ignoresSafeArea()
                }
            } else {
                NavigationStack {
                    VStack(spacing: 0) {
                        ScrollView {
                            intro
                                .padding(.horizontal, 96)
                                .padding(.top, 24)
                                .padding(.bottom, 48)
                            // Med största text får panelen inte plats under innehållet, och scrollar med det.
                            if typeSize.isAccessibilitySize {
                                WideIntroPanel(stacked: true)
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        if !typeSize.isAccessibilitySize {
                            WideIntroPanel(stacked: true)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    // Panelen går ända ned till skärmens kant, och kärlen klipps av den.
                    .ignoresSafeArea(edges: .bottom)
                    .toolbar { settingsButton }
                    .background(Color.Theme.bg.ignoresSafeArea())
                }
            }
        }
        // Tangentbordet för ett ark krymper annars höjden, så att stående byter till den liggande layouten.
        .ignoresSafeArea(.keyboard)
        .background(Color.Theme.bg.ignoresSafeArea())
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = model.lastStorageError {
                // Ett felmeddelande i flödet, som på iPhone.
                Button { model.clearStorageError() } label: {
                    MessageCard(style: .warning, icon: "exclamationmark.triangle", title: "Något gick fel", message: "\(error) Tryck för att stänga.")
                }
                .buttonStyle(.pressable)
                .padding(.bottom, 12)
            }
            HomeEmptyIntro(
                entrance: entrance,
                binFirstRound: HomeEmptyIntro.binFirstRound(entrance: entrance, reduceMotion: reduceMotion),
                onAdd: { flow.sheet = .add },
                onKommun: { flow.sheet = .kommun }
            )
            HomeDisclaimer()
                .cardEntrance(shown: !entrance.hidesCards, index: 5)
        }
    }

    @ToolbarContentBuilder
    private var settingsButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { flow.sheet = .settings } label: { Label("Inställningar", systemImage: "gearshape") }
        }
    }
}

/// Den gröna panelen i tomt läge: rubriken, alla sex fraktionerna, vad appen gör och tre kärl längs nederkanten.
/// Kärlen och bakgrunden är dekoration. Rubriken, chipsen och listan läses av VoiceOver.
private struct WideIntroPanel: View {
    /// Stående: panelen står nederst, med listan i en egen kolumn till höger.
    let stacked: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let fractions: [(id: String, info: FractionInfo)] = [
        ("rest", FractionInfo(name: "Restavfall", short: "Rest", color: "", icon: "trash-2")),
        ("mat", FractionInfo(name: "Matavfall", short: "Mat", color: "", icon: "apple")),
        ("papper", FractionInfo(name: "Pappersförpackningar", short: "Papper", color: "", icon: "package")),
        ("plast", FractionInfo(name: "Plastförpackningar", short: "Plast", color: "", icon: "cup-soda")),
        ("glas", FractionInfo(name: "Glas", short: "Glas", color: "", icon: "wine")),
        ("metall", FractionInfo(name: "Metall", short: "Metall", color: "", icon: "cylinder")),
    ]

    /// Samma ordalag som App Store-beskrivningen.
    private static let features: [(icon: String, text: String)] = [
        ("calendar.badge.clock", "Nästa tömning och dagar kvar för varje kärl"),
        ("bell", "Påminnelse kvällen före, samma morgon eller båda"),
        ("lock", "Live Activity på låsskärmen"),
        ("square.grid.2x2", "Widget på hemskärmen"),
        ("person.2", "Dela adresser med hushållet"),
        ("checkmark.shield", "Inget konto, ingen reklam, ingen spårning"),
    ]

    private var shape: UnevenRoundedRectangle {
        stacked
            ? UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40, style: .continuous)
            : UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 40, style: .continuous)
    }

    var body: some View {
        Group {
            if !stacked && typeSize.isAccessibilitySize {
                // Med största text ryms panelen inte i fönstrets höjd. Då scrollar den, så att inget klipps.
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                content
                    .frame(maxWidth: .infinity, maxHeight: stacked ? nil : .infinity, alignment: .topLeading)
            }
        }
        .background(LinearGradient(colors: [Color.Theme.primary, Color.Theme.brandText], startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stacked && !typeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 32) {
                    headingAndChips
                        .frame(maxWidth: .infinity, alignment: .leading)
                    featureList(size: 15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    headingAndChips
                    featureList(size: 17)
                }
            }
            Spacer(minLength: 32)
            bins
        }
        .padding(.top, stacked ? 44 : 72)
        .padding(.horizontal, stacked ? 56 : 64)
    }

    private var headingAndChips: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Alla kärl\npå ett ställe.")
                .font(.brand(48, weight: .bold, relativeTo: .largeTitle))
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color.Theme.onPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 8) {
                ForEach(Self.fractions, id: \.id) { fraction in
                    FractionChip(id: fraction.id, info: fraction.info)
                }
            }
        }
    }

    private func featureList(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: stacked ? 12 : 14) {
            ForEach(Self.features, id: \.text) { feature in
                HStack(spacing: 14) {
                    Image(systemName: feature.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.Theme.onPrimary)
                        .frame(width: 32, height: 32)
                        .background(Color.Theme.cardOverlay, in: Circle())
                        .accessibilityHidden(true)
                    Text(feature.text)
                        .font(.ui(size, weight: .bold, relativeTo: .body))
                        .foregroundStyle(Color.Theme.onPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Tre kärl i fraktionsfärg, som sticker upp från nederkanten och klipps av den. Dolda för VoiceOver.
    private var bins: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * (stacked ? 0.29 : 0.34)
            let step = width * 0.96
            let lift: [CGFloat] = stacked ? [10, 30, 0] : [20, 70, 0]
            ZStack(alignment: .topLeading) {
                ForEach(Array([Color.Theme.fracPapper, Color.Theme.fracPlast, Color.Theme.fracGlas].enumerated()), id: \.offset) { index, color in
                    FractionBin(color: color, width: width)
                        .offset(x: proxy.size.width * (stacked ? 0.27 : 0.03) + step * CGFloat(index), y: lift[index])
                }
            }
        }
        // Panelens kant klipper kärlen, så att bara överdelen syns.
        .frame(height: stacked ? 150 : 340)
        .padding(.horizontal, stacked ? -56 : -64)
        .accessibilityHidden(true)
    }
}
