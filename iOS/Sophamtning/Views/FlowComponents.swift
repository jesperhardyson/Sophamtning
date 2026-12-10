import SophamtningDesign
import SophamtningKit
import SwiftUI
import UIKit

// Delar som kommunfrågan, adressökningen och områdesvalet delar.

enum AddRoute: Hashable {
    case kommun
    case search(source: String?)
    /// `place` är platsen som områdena hämtades för. Utan plats finns inte "Hitta område med senaste tömningen".
    /// `sources` är källorna som svarade, med förklaringen överst i områdesvalet.
    case areas(title: String, place: String?, hits: [SearchHit], sources: [AreaSource])
    /// Områdesvalet för kommunen som den sparade adressen hör till, hämtat när vyn öppnas ("Välj område igen").
    case reselect(AddressKey)
}

/// Adressflödet i ett ark. Efter en sparad adress anropas `onSaved`, som stänger arket.
struct AddFlowView: View {
    let model: AppModel
    let root: AddRoute
    let onClose: () -> Void
    let onSaved: () -> Void
    /// Nyckeln till området som valdes, strax före `onSaved`. Bara områdesvalen anropar den.
    var onChosen: (AddressKey) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            destination(root, isRoot: true)
                .navigationDestination(for: AddRoute.self) { destination($0, isRoot: false) }
        }
    }

    @ViewBuilder
    private func destination(_ route: AddRoute, isRoot: Bool) -> some View {
        Group {
            switch route {
            case .kommun: KommunCheckView(model: model)
            case .search(let source): SearchView(model: model, presetSource: source, onSaved: onSaved)
            case .areas(let title, let place, let hits, let sources):
                AreaPickerView(model: model, title: title, place: place, hits: hits, sources: sources, onSaved: onSaved, onChosen: onChosen)
            case .reselect(let key):
                ReselectAreaView(model: model, address: key, onSaved: onSaved, onChosen: onChosen, onClose: onClose)
            }
        }
        .toolbar {
            if isRoot {
                ToolbarItem(placement: .cancellationAction) {
                    // Systemets stängknapp i glas, som i iOS 26.
                    Button("Stäng", systemImage: "xmark", role: .close) { onClose() }
                }
            }
        }
    }
}

/// "Välj område igen": hämtar områdena för adressens kommun när vyn öppnas och visar sedan områdesvalet. Går hämtningen
/// inte visas samma fel som i kommunfrågan, med Försök igen. Ett tekniskt fel säger aldrig att kommunen saknas.
struct ReselectAreaView: View {
    let model: AppModel
    let address: AddressKey
    let onSaved: () -> Void
    let onChosen: (AddressKey) -> Void
    let onClose: () -> Void

    private enum Phase {
        case loading
        case failed
        case loaded(title: String, place: String, response: SearchResponse)
    }

    @State private var phase = Phase.loading
    @State private var attempt = 0

    var body: some View {
        switch phase {
        case .loading:
            ProgressView("Hämtar områden")
                .font(.ui(17, weight: .semibold, relativeTo: .body))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.Theme.bg.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .task(id: attempt) { await load() }
        case .failed:
            failedView
        case .loaded(let title, let place, let response):
            AreaPickerView(model: model, title: title, place: place, hits: response.addresses, sources: response.sources,
                           onSaved: onSaved, onChosen: onChosen)
        }
    }

    private func load() async {
        // Adressen finns inte längre, till exempel efter en synk: då finns inget att välja om, och flödet stängs.
        guard let saved = model.addresses.first(where: { $0.key == address }) else {
            onClose()
            return
        }
        let place = shortKommunName(saved.kommun)
        let response = try? await model.api.areas(place: place)
        guard !Task.isCancelled else { return }
        // Inga områden alls är inget svar att visa: kommunen har områden, så det är ett fel.
        guard let response, !response.addresses.isEmpty else {
            phase = .failed
            return
        }
        phase = .loaded(title: kommunDisplayName(saved.kommun), place: place, response: response)
    }

    private var failedView: some View {
        ScrollView {
            TechnicalErrorCard { phase = .loading; attempt += 1 }
                .padding(.horizontal, 24)
                .padding(.top, 8)
        }
        .background(Color.Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// "Kunde inte kontrollera just nu" med Försök igen. Ett tekniskt fel säger aldrig att kommunen saknas.
struct TechnicalErrorCard: View {
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "icloud.slash")
                    .font(.system(.title3))
                    .foregroundStyle(Color.Theme.warn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kunde inte kontrollera just nu")
                        .font(.ui(20, weight: .heavy, relativeTo: .headline))
                        .foregroundStyle(Color.Theme.warn)
                    Text("Försök igen om en stund. Det betyder inte att kommunen saknas.")
                        .font(.ui(16, weight: .semibold, relativeTo: .callout))
                        .foregroundStyle(Color.Theme.text)
                }
            }
            Button(action: onRetry) { PrimaryButtonLabel(title: "Försök igen") }
                .buttonStyle(.pressable)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.Theme.warnBg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct FlowSearchField: View {
    let placeholder: String
    @Binding var text: String
    /// Fältet får fokus när skärmen visas, så att tangentbordet syns utan tryck.
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(.body))
                .foregroundStyle(Color.Theme.text)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .font(.ui(18, weight: .semibold, relativeTo: .body))
                .foregroundStyle(Color.Theme.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.Theme.text2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, -12)
                .accessibilityLabel("Rensa")
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 48)
        .background(Color.Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.Theme.border))
        .task {
            // I ett ark tar fokus emot först när övergången är klar.
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
    }
}

/// Lägger innehållet på en rad, men under varandra med tillgänglighetsstorlekar på text, så att ingen text
/// bryts mitt i ett ord eller trängs ihop.
struct AdaptiveStack<Content: View>: View {
    var spacing: CGFloat = 12
    var verticalSpacing: CGFloat?
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: verticalSpacing ?? spacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

/// Primärknapp, 52 hög och helt rund. Används både för knappar och navigeringslänkar.
struct PrimaryButtonLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.ui(17, weight: .heavy, relativeTo: .headline))
            .foregroundStyle(Color.Theme.onPrimary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .background(Color.Theme.primary, in: Capsule())
    }
}

/// Vit lista med avgränsare, som träffarna och områdena.
struct ResultList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.Theme.border))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct ResultDivider: View {
    var body: some View { Rectangle().fill(Color.Theme.border).frame(height: 1) }
}

/// Sparar adressen och anropar `onSaved` om det gick. Går det inte visar vyn sitt eget fel, så modellens
/// lagringsfel rensas för att inte dyka upp en gång till på hemskärmen.
@MainActor
func save(_ hit: SearchHit, in model: AppModel, onSaved: () -> Void) -> Bool {
    model.clearStorageError()
    guard model.add(hit) else {
        model.clearStorageError()
        return false
    }
    onSaved()
    return true
}

let saveFailedMessage = "Adressen kunde inte sparas. Försök igen."


/// Källans namn för ett id, annars id:t med stor bokstav.
func sourceName(_ id: String, in sources: [Source]?) -> String {
    if let name = sources?.first(where: { $0.id == id })?.name { return name }
    return id.prefix(1).uppercased() + id.dropFirst()
}

func capitalizedFirst(_ text: String) -> String {
    text.prefix(1).uppercased() + text.dropFirst()
}

/// En träff som valts, med ett id som skiljer träffar från olika källor åt.
struct HitSelection: Identifiable {
    let hit: SearchHit
    var id: String { "\(hit.source)/\(hit.id)" }
}

let tipLink = WebLink(url: URL(string: "https://sopor.hardyson.se/bidra")!)!

/// Adressen och platsen på en rad, med komma emellan: "Storgatan 12, Krylbo · Avesta kommun". Raden bryts när den inte
/// får plats. Har raderna ett namn står det först, något större, på en egen rad. VoiceOver läser allt som en text, utan
/// mittpunkt: "Hemma, Storgatan 12, Krylbo, Avesta kommun".
struct AddressLinesView: View {
    let lines: HomeContent.AddressLines
    /// Radens storlek. Namnet är två punkter större.
    let size: CGFloat
    let addressStyle: TextStyleChoice
    var addressColor: Color = Color.Theme.text2
    /// Sökträffarna har adressen som rubrik, i fetare stil.
    var addressWeight: Font.Weight = .semibold

    /// Avståndet från raderna under sidans stora rubrik till innehållet under, lika i adressvyn och i Hela schemat.
    static let bottomSpacing: CGFloat = 20

    /// Textstilen som storleken följer med Dynamic Type.
    enum TextStyleChoice {
        case body, subheadline

        var address: Font.TextStyle { self == .body ? .body : .subheadline }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Namnet står bara här där rubriken är något annat, som i Hela schemat.
            if !lines.name.isEmpty {
                Text(lines.name)
                    .font(.ui(size + 2, weight: .heavy, relativeTo: addressStyle == .body ? .headline : .subheadline))
                    .foregroundStyle(Color.Theme.text)
            }
            if !lines.singleLine.isEmpty {
                Text(lines.singleLine)
                    .font(.ui(size, weight: addressWeight, relativeTo: addressStyle.address))
                    .foregroundStyle(addressColor)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.accessibilityLabel)
    }
}

/// Sidmarginalen på sidor med systemets stora rubrik, så att innehållet har samma kant som rubriken. Det är systemets
/// minsta marginal, 16 eller 20 punkter beroende på skärmen.
@MainActor
enum PageMargin {
    static var horizontal: CGFloat {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { scene in scene as? UIWindowScene }
            .flatMap { scene in scene.windows }
        let window = windows.first { window in window.isKeyWindow } ?? windows.first
        return window?.rootViewController?.systemMinimumLayoutMargins.leading ?? 16
    }
}

/// En rad i en `ResultList` med en ikon i en rund platta, en titel, en förklarande rad och en chevron. Används för val som
/// inte är en adress eller ett område: "Välj område i …" i sökningen och "Vet du inte vilket område?" i listan. Som en
/// knapp läser VoiceOver titeln och raden under.
struct IconPlateRowLabel: View {
    let icon: String
    let title: String
    let subtitle: String
    var horizontalPadding: CGFloat = 16
    var verticalPadding: CGFloat = 14
    @ScaledMetric(relativeTo: .body) private var plate: CGFloat = 40
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Plattan växer med texten men aldrig över 56 pt.
    private var plateSize: CGFloat { min(plate, 56) }

    var body: some View {
        // Med tillgänglighetsstorlekar står plattan ovanför texten, så att orden får hela bredden och inte bryts mitt i.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            Image(systemName: icon)
                .font(.system(.body, weight: .semibold))
                .foregroundStyle(Color.Theme.brandText)
                .frame(width: plateSize, height: plateSize)
                .background(Color.Theme.brandSoft, in: Circle())
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.ui(18, weight: .heavy, relativeTo: .body))
                        .foregroundStyle(Color.Theme.text)
                    Text(subtitle)
                        .font(.ui(16, weight: .semibold, relativeTo: .callout))
                        .foregroundStyle(Color.Theme.text2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").foregroundStyle(Color.Theme.text2).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.hasSuffix("?") ? "\(title) \(subtitle)" : "\(title). \(subtitle)")
    }
}
