import SophamtningDesign
import SophamtningKit
import SwiftUI

// MARK: Arken

enum HomeSheet: Identifiable {
    case settings, add, kommun, household
    /// Adressflödet för kortet om ett ändrat område.
    case reselect(AreaChangeCard)

    var id: String {
        switch self {
        case .settings: "settings"
        case .add: "add"
        case .kommun: "kommun"
        case .household: "household"
        case .reselect(let card): "reselect/\(card.id)"
        }
    }
}

/// Arket som är öppet på hemskärmen, och det adressflödet behöver veta när det sparar. Samma i båda layouterna.
@MainActor
@Observable
final class HomeSheetFlow {
    var sheet: HomeSheet?
    /// Adressen som ersätts när sökningen "Sök igen" sparar en ny, och adresserna som fanns innan sökningen öppnades.
    var replacing: AddressKey?
    var knownKeys: Set<AddressKey> = []
    /// Området som valdes i adressflödet för "Välj område igen".
    var chosenKey: AddressKey?
    /// Ökar när en adress eller ett område har sparats. Räknaren ligger här, eftersom arket stängs i samma
    /// uppdatering, så att den lätta vibrationen alltid hinner spelas.
    var saves = 0

    /// "Sök igen" för en adress som källan inte längre känner igen. Den gamla ersätts först när en ny är sparad.
    func searchAgain(_ key: AddressKey, addresses: [SavedAddress]) {
        replacing = key
        knownKeys = Set(addresses.map(\.key))
        sheet = .add
    }

    /// "Välj område igen" på kortet om ett ändrat område.
    func startAreaChange(_ card: AreaChangeCard, addresses: [SavedAddress]) {
        chosenKey = nil
        knownKeys = Set(addresses.map(\.key))
        sheet = .reselect(card)
    }
}

/// Hemskärmens ark: Inställningar, Hushåll och adressflödet. Arket Hushåll öppnas också efter en accepterad inbjudan.
private struct HomeSheets: ViewModifier {
    let model: AppModel
    @Bindable var flow: HomeSheetFlow

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .light), trigger: flow.saves)
            // Efter en accepterad inbjudan öppnas arket Hushåll. Är Inställningar öppet öppnar den vyn arket i stället.
            .onChange(of: model.householdSheetRequested, initial: true) { presentRequestedHousehold() }
            .sheet(item: $flow.sheet, onDismiss: { flow.replacing = nil; flow.chosenKey = nil; presentRequestedHousehold() }) { sheet in
                switch sheet {
                case .settings: SettingsView(model: model, onClose: { flow.sheet = nil })
                case .household: HouseholdSheet(model: model)
                case .add: addFlow(root: .search(source: nil))
                case .kommun: addFlow(root: .kommun)
                case .reselect(let card): addFlow(root: root(for: card), changing: card)
                }
            }
    }

    /// Öppnar arket Hushåll när en inbjudan har accepterats och inget annat ark är öppet.
    private func presentRequestedHousehold() {
        guard model.householdSheetRequested, flow.sheet == nil else { return }
        model.householdSheetShown()
        flow.sheet = .household
    }

    /// Adressflödet. Efter en sparad adress stängs arket, och hemskärmen hämtar schemat.
    private func addFlow(root: AddRoute, changing card: AreaChangeCard? = nil) -> some View {
        AddFlowView(model: model, root: root, onClose: { flow.sheet = nil }, onSaved: {
            if let card {
                // Schemat hämtas när adressen har bytts, inte före.
                finishAreaChange(card)
            } else {
                if let old = flow.replacing, let new = model.addresses.first(where: { !flow.knownKeys.contains($0.key) })?.key {
                    // "Sök igen": den gamla adressen ersätts först nu, när den nya är sparad.
                    model.replace(old, with: new)
                }
                Task { await model.refreshAll(manual: false) }
            }
            flow.sheet = nil
            flow.saves += 1
        }, onChosen: { flow.chosenKey = $0 })
    }

    /// Roten i adressflödet för "Välj område igen": områdena för kommunen, eller bara efterföljarna för ett nedlagt område.
    private func root(for card: AreaChangeCard) -> AddRoute {
        switch card.kind {
        case .moved:
            return .reselect(card.address)
        case .retired(_, let successors):
            guard let address = model.addresses.first(where: { $0.key == card.address }) else { return .reselect(card.address) }
            return .areas(title: "Välj nytt område", place: nil, hits: AreaChanges.successorHits(for: address, successors: successors), sources: [])
        }
    }

    /// Efter ett område i flödet: ett nytt område ersätter adressen. Samma område som förut bekräftar det bara, och ett
    /// område som redan var sparat ersätter adressen men behåller sitt namn.
    private func finishAreaChange(_ card: AreaChangeCard) {
        // Bara det valda området avgör. En adress som hushållet la till medan arket var öppet ska inte väljas.
        let chosen = flow.chosenKey
        let wasSaved = chosen.map { flow.knownKeys.contains($0) } ?? false
        Task {
            if let chosen {
                if chosen == card.address {
                    if case .moved = card.kind { model.confirmArea(card) }
                } else {
                    await model.replaceArea(card, with: chosen, newWasSaved: wasSaved)
                }
            }
            await model.refreshAll(manual: false)
        }
    }
}

extension View {
    /// Hemskärmens ark, i båda layouterna.
    func homeSheets(model: AppModel, flow: HomeSheetFlow) -> some View {
        modifier(HomeSheets(model: model, flow: flow))
    }
}

// MARK: Korten

/// Korten överst på hemskärmen: meddelanden från källan, områdesbyten, "Vill du bli påmind?" och "gick med i hushållet".
/// Korten står direkt i den omgivande stacken, med samma avstånd under varje kort.
struct HomeCards: View {
    let model: AppModel
    let flow: HomeSheetFlow
    /// Huvudadressen, som "Vill du bli påmind?" gäller.
    let primaryKey: AddressKey
    /// Den valda adressen i den breda layouten. Ett kort för en annan adress nämner då adressens namn. På iPhone står alla
    /// kort på hemskärmen, och inget kort behöver nämna sin adress.
    var selection: Selection = .none
    let onOpenLink: (WebLink) -> Void

    enum Selection: Equatable {
        case none
        case selected(AddressKey?)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Sant när minst ett kort visas.
    static func hasCards(_ model: AppModel) -> Bool {
        !model.visibleSourceMessages.isEmpty || !model.visibleAreaChanges.isEmpty || model.showsReminderOffer || model.householdMembersText != nil
    }

    var body: some View {
        ForEach(model.visibleSourceMessages) { item in
            SourceMessageCard(model: model, item: item, onOpenLink: onOpenLink) {
                withAnimation(Motion.transition(reduceMotion: reduceMotion)) { model.dismissSourceMessage(item) }
            }
            .padding(.bottom, 16)
            .transition(.opacity)
        }
        ForEach(model.visibleAreaChanges) { card in
            AreaChangeCardView(card: card, addressName: addressName(for: card.address), onChange: {
                flow.startAreaChange(card, addresses: model.addresses)
            }, onClose: card.closable ? {
                withAnimation(Motion.transition(reduceMotion: reduceMotion)) { dismissAreaMessage(card) }
            } : nil)
            .padding(.bottom, 16)
            .transition(.opacity)
        }
        if model.showsReminderOffer {
            ReminderOfferCard(
                addressName: addressName(for: primaryKey),
                onAccept: { model.toggleNotifications(true, for: primaryKey, onTurnedOn: {}) },
                onDecline: { withAnimation(Motion.transition(reduceMotion: reduceMotion)) { model.dismissReminderOffer() } }
            )
            .padding(.bottom, 16)
            .transition(.opacity)
        }
        if let joined = model.householdMembersText {
            HouseholdJoinedCard(
                text: joined,
                onOpen: { flow.sheet = .household },
                onClose: { withAnimation(Motion.transition(reduceMotion: reduceMotion)) { model.clearMembersNotice() } }
            )
            .padding(.bottom, 16)
            .transition(.opacity)
        }
    }

    private func addressName(for key: AddressKey) -> String? {
        guard case .selected(let selected) = selection else { return nil }
        return WideLayout.cardAddressName(for: key, selected: selected, addresses: model.addresses)
    }

    /// Krysset på ett flyttat område stänger bara meddelandet. Det bekräftar inte området.
    private func dismissAreaMessage(_ card: AreaChangeCard) {
        guard let message = card.message else { return }
        model.dismissSourceMessage(ActiveSourceMessage(source: card.address.source, message: message))
    }
}

/// "Vill du bli påmind?" efter att den första adressen har sparats. Påminnelser är avstängda från början, och kortet
/// gör valet synligt utan att något schemaläggs förrän användaren trycker **Påminn mig**. Det visas en gång.
private struct ReminderOfferCard: View {
    /// Huvudadressens namn, när kortet står vid en annan adress.
    var addressName: String?
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(WideLayout.cardTitle("Vill du bli påmind?", addressName: addressName))
                        .font(.ui(18, weight: .heavy, relativeTo: .headline))
                        .foregroundStyle(Color.Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Få en notis kvällen före varje tömning. Du kan ändra det när som helst.")
                        .font(.ui(16, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Color.Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "bell.badge")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(Color.Theme.primary)
                    .accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { buttons }
                VStack(spacing: 8) { buttons }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.Theme.border))
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onAccept) { PrimaryButtonLabel(title: "Påminn mig") }
            .buttonStyle(.pressable)
        Button(action: onDecline) {
            Text("Inte nu")
                .font(.ui(17, weight: .heavy, relativeTo: .headline))
                .foregroundStyle(Color.Theme.primary)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.pressable)
    }
}

/// Ett meddelande från källan, till exempel att hämtrutterna läggs om. Länken har samma ordval som på sajten.
private struct SourceMessageCard: View {
    let model: AppModel
    let item: ActiveSourceMessage
    let onOpenLink: (WebLink) -> Void
    let onClose: () -> Void

    var body: some View {
        MessageCard(
            style: .neutral,
            icon: "megaphone",
            title: item.message.title,
            message: item.message.text,
            // Bara https-länkar visas, och de öppnas i appens webbvy.
            link: item.message.url.flatMap(WebLink.init(url:)).map { link in
                MessageCard.Link(title: model.sourceName(for: item.source).map { "Läs mer hos \($0)" } ?? "Läs mer") { onOpenLink(link) }
            },
            closeLabel: "Stäng meddelandet",
            onClose: onClose
        )
    }
}

/// Ett område som källan ändrar. Knappen står där länken brukar stå och läses som en knapp. Ett nedlagt område har inget
/// kryss, eftersom det inte går att stänga bort utan att välja nytt.
private struct AreaChangeCardView: View {
    let card: AreaChangeCard
    /// Adressens namn, när kortet står vid en annan adress.
    var addressName: String?
    let onChange: () -> Void
    let onClose: (() -> Void)?

    var body: some View {
        MessageCard(
            style: .neutral,
            icon: "map",
            title: WideLayout.cardTitle(card.title, addressName: addressName),
            message: card.text,
            link: MessageCard.Link(title: card.buttonTitle, isButton: true, open: onChange),
            closeLabel: "Stäng meddelandet",
            onClose: onClose
        )
    }
}

/// "Sofie gick med i hushållet" överst på hemskärmen, i samma stil som `MessageCard`. Ett tryck öppnar arket Hushåll,
/// och krysset stänger raden. Krysset står i kortet, så att texten aldrig hamnar under det.
private struct HouseholdJoinedCard: View {
    let text: String
    let onOpen: () -> Void
    let onClose: () -> Void
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 18

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "person.2")
                        .font(.system(size: iconSize))
                        .foregroundStyle(Color.Theme.text)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text)
                            .font(.ui(15, weight: .heavy, relativeTo: .subheadline))
                            .foregroundStyle(Color.Theme.text)
                        Text("Tryck för att se hushållet.")
                            .font(.ui(14, weight: .semibold, relativeTo: .footnote))
                            .foregroundStyle(Color.Theme.text2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Öppnar Hushåll")
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(Color.Theme.text2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stäng")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.Theme.surface2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: Tomt läge

/// Det tomma läget utan adresser: kärlet, rubriken, fältet som öppnar adressökningen och frågan om kommunens schema.
/// Samma på iPhone och i den breda layouten. Delarna kommer in i ordning efter introt.
struct HomeEmptyIntro: View {
    let entrance: StartEntrance
    let binFirstRound: Date?
    let onAdd: () -> Void
    let onKommun: () -> Void

    /// När kärlet i tomt läge och bredvid rubriken spelar sitt första varv: när det har kommit in efter introt, direkt
    /// utan start från början, och inte medan korten väntar på introt. Båda står först i inträdet.
    static func binFirstRound(entrance: StartEntrance, reduceMotion: Bool) -> Date? {
        if entrance.hidesCards { return nil }
        guard let begin = entrance.begin else { return .distantPast }
        return begin.addingTimeInterval(EntranceTimeline.flipDelay(cardIndex: 0, reduceMotion: reduceMotion))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Kärlet spelar ett varv när det har kommit in, och efter introt. Ytan ovanför kärlet är till för fraktionen
            // som faller, så kärlet står ungefär där logotypen stod.
            // Pratbubblorna står under kärlet och växer nedåt över rubriken. Ovanför kärlet skulle verktygsfältet dölja dem.
            BinRoundView(firstRound: binFirstRound, bubblePlacement: .belowBin)
                .frame(maxWidth: .infinity)
                .padding(.top, -24)
                .padding(.bottom, 33)
                .cardEntrance(shown: !entrance.hidesCards, index: 0)
                // Pratbubblorna står framför rubriken.
                .zIndex(1)
            Text("När töms dina kärl?")
                .font(.brand(34, relativeTo: .largeTitle))
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color.Theme.text)
                .accessibilityAddTraits(.isHeader)
                .cardEntrance(shown: !entrance.hidesCards, index: 1)
            Text("Skriv in din adress så ser du vilka kärl som töms och när. Inget konto behövs.")
                .font(.ui(18, weight: .semibold, relativeTo: .body))
                .foregroundStyle(Color.Theme.text2)
                .padding(.top, 14)
                .cardEntrance(shown: !entrance.hidesCards, index: 1)
            // Fältet öppnar adressökningen.
            Button(action: onAdd) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(.body))
                        .accessibilityHidden(true)
                    Text("Gata och husnummer")
                        .font(.ui(18, weight: .semibold, relativeTo: .body))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.Theme.text2)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .background(Color.Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.Theme.border))
            }
            .buttonStyle(.pressable)
            .padding(.top, 24)
            .cardEntrance(shown: !entrance.hidesCards, index: 2)
            Label {
                Text("Adressen sparas bara i din telefon.")
                    .font(.ui(15, weight: .bold, relativeTo: .subheadline))
            } icon: {
                Image(systemName: "checkmark.shield")
            }
            .foregroundStyle(Color.Theme.brandText)
            .padding(.top, 16)
            .cardEntrance(shown: !entrance.hidesCards, index: 3)
            Button(action: onKommun) {
                HStack(spacing: 14) {
                    Image(systemName: "map")
                        .font(.system(.title3, weight: .semibold))
                        .foregroundStyle(Color.Theme.brandText)
                        .frame(width: 44, height: 44)
                        .background(Color.Theme.brandSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Finns min kommuns hämtningsschema?")
                        .font(.ui(18, weight: .heavy, relativeTo: .headline))
                        .foregroundStyle(Color.Theme.text)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.Theme.text2)
                        .accessibilityHidden(true)
                }
                .padding(14)
                .background(Color.Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.Theme.border))
            }
            .buttonStyle(.pressable)
            .padding(.top, 20)
            .cardEntrance(shown: !entrance.hidesCards, index: 4)
        }
    }
}

/// Raden om att appen är inofficiell, sist på hemskärmen.
struct HomeDisclaimer: View {
    var body: some View {
        Text("Inofficiell app, inte kopplad till någon kommun. Vid avvikelser gäller kommunens information.")
            .font(.ui(15, weight: .semibold, relativeTo: .footnote))
            .foregroundStyle(Color.Theme.text2)
            .padding(.top, 32)
    }
}
