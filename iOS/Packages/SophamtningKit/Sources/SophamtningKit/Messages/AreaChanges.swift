import Foundation

/// Ett kort om att en sparad adress hör till ett område som källan ändrar. Kortet bär adressen, så att knappen kan byta den.
public struct AreaChangeCard: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// Orter har flyttat mellan områden. Området finns kvar.
        case moved
        /// Området läggs ner, och efterföljarna kommer ur `replacedBy`.
        case retired(on: DayDate, successors: [AreaSuccessor])
    }

    public let address: AddressKey
    public let kind: Kind
    /// Områdesmeddelandet som gäller. `nil` bara för ett nedlagt område vars meddelande inte gäller.
    public let message: SourceMessage?
    public let title: String
    public let text: String
    public let buttonTitle: String

    public init(address: AddressKey, kind: Kind, message: SourceMessage?, title: String, text: String, buttonTitle: String) {
        self.address = address
        self.kind = kind
        self.message = message
        self.title = title
        self.text = text
        self.buttonTitle = buttonTitle
    }

    /// Ett nedlagt område går inte att stänga förrän användaren har valt.
    public var closable: Bool {
        if case .moved = kind { return true }
        return false
    }

    public var id: String { "\(address.source)/\(address.id)" }
}

public enum AreaChanges {
    private static let prefix = "omrade-"

    public static func isAreaMessage(_ message: SourceMessage) -> Bool {
        message.id.hasPrefix(prefix)
    }

    /// Korten för de sparade adresserna, i adresslistans ordning. Ett nedlagt område visas även när meddelandet är stängt,
    /// och ett flyttat område döljs när meddelandet är stängt.
    public static func cards(addresses: [SavedAddress], responses: [AddressKey: AddressResponse], memory: SourceMessageMemory, today: DayDate) -> [AreaChangeCard] {
        addresses.compactMap { address in
            guard let response = responses[address.key] else { return nil }
            let message = response.messages.first { isAreaMessage($0) && $0.validFrom <= today && today <= $0.validTo }
            let several = addresses.filter { $0.key.source == address.key.source }.count > 1

            if let area = response.area, let retiredOn = area.retiredOn, let successors = area.replacedBy, !successors.isEmpty {
                let name = area.label ?? address.street
                let year = retiredOn.year == today.year ? "" : " \(retiredOn.year)"
                return AreaChangeCard(
                    address: address.key,
                    kind: .retired(on: retiredOn, successors: successors),
                    message: message,
                    title: message?.title ?? "Området läggs ner",
                    text: message?.text ?? "\(name) läggs ner \(SwedishFormat.dayNumber(retiredOn)) \(SwedishFormat.monthName(retiredOn))\(year). Välj ditt nya område.",
                    buttonTitle: several ? "Välj nytt område för \(address.displayName)" : "Välj nytt område"
                )
            }
            guard let message, !memory.isDismissed(SourceMessageKey(source: address.key.source, id: message.id)) else { return nil }
            return AreaChangeCard(
                address: address.key,
                kind: .moved,
                message: message,
                title: message.title,
                text: message.text,
                buttonTitle: several ? "Välj område igen för \(address.displayName)" : "Välj område igen"
            )
        }
    }

    /// "omrade-2027-trakt-8" för trakt-8 → "omrade-2027-trakt-3" för trakt-3. `nil` när id:t inte slutar på det gamla områdets id.
    public static func messageId(_ id: String, movedFrom old: String, to new: String) -> String? {
        guard id.hasPrefix(prefix), id.hasSuffix("-" + old) else { return nil }
        return String(id.dropLast(old.count)) + new
    }

    /// Efterföljarna som områdesval, för områdesvalet utan sökning. Dagen och områdesnumret blir raden under namnet.
    public static func successorHits(for address: SavedAddress, successors: [AreaSuccessor]) -> [SearchHit] {
        successors.map { successor in
            let detail = [successor.day, successor.label].compactMap { $0 }.joined(separator: " · ")
            return SearchHit(
                id: successor.id, street: successor.name, locality: address.locality, kommun: address.kommun, source: address.key.source,
                detail: detail.isEmpty ? nil : detail, selection: "area", notice: nil, areasUrl: nil, url: successor.url
            )
        }
    }
}
