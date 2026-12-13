import Foundation

/// Aktivitetens texter. De använder datum, aldrig "i morgon", eftersom innehållet inte uppdateras under natten.
extension PickupActivityContent {
    public static let alertTitle = "Ställ ut kärlen"
    /// Rubriken när kärlen är utställda.
    public static let placedOutTitle = "Kärlen är utställda"
    /// Knappen i aktiviteten. VoiceOver läser den som `placedOutTitle`.
    public static let doneButton = "Klart"

    /// Rubriken: vad som ska göras, eller att det är gjort.
    public var title: String { placedOut ? Self.placedOutTitle : Self.alertTitle }

    /// Raden under rubriken: vem och när när kärlen är utställda och det är känt, annars adressen och datumet.
    public var detailLine: String { placedOutDetail ?? subtitle }

    /// "måndag 9 november", eller "ca måndag 9 november".
    var lowercasedDate: String {
        SwedishFormat.estimated(dateText.prefix(1).lowercased() + dateText.dropFirst(), estimated)
    }

    /// "Hemma: Restavfall och Matavfall töms måndag 9 november." Med "ca" när datumet är beräknat och varningen sist.
    public var alertBody: String {
        var text = "\(fractionsLine) töms \(lowercasedDate)."
        if let warning { text += " \(warning)" }
        return text
    }

    /// "Hemma · måndag 9 november".
    public var subtitle: String { "\(addressName) · \(lowercasedDate)" }

    /// "Mån 9 nov", eller "ca mån 9 nov".
    public var shortDate: String {
        estimated ? "ca " + shortDateText.lowercased() : shortDateText
    }

    /// "Mån", eller "ca mån". För Dynamic Islands kompakta läge, där ett längre datum gör ön så bred att statusraden trängs
    /// undan. Veckodagen räcker, eftersom aktiviteten bara lever kvällen före eller samma dag. Hela datumet syns i de andra lägena.
    public var compactDate: String {
        let weekday = shortDateText.split(separator: " ").first.map { String($0) } ?? shortDateText
        return estimated ? "ca " + weekday.lowercased() : weekday
    }

    /// "Restavfall, Matavfall och Glas".
    public var fractionNames: String {
        let names = fractions.map(\.name)
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return "\(names.dropLast().joined(separator: ", ")) och \(last)"
    }

    /// "Hemma: Restavfall och Matavfall".
    public var fractionsLine: String { "\(addressName): \(fractionNames)" }

    /// Fraktionerna som små chips på högst två rader. Alla får plats, och ingen döljs. Upp till tre ryms på en rad.
    public var fractionRows: [[ActivityFraction]] {
        guard fractions.count > 3 else { return fractions.isEmpty ? [] : [fractions] }
        let first = (fractions.count + 1) / 2
        return [Array(fractions.prefix(first)), Array(fractions.dropFirst(first))]
    }

    /// Fraktionerna går före varningen. Tar de två rader får varningen en, och kapas hellre än att något annat försvinner.
    public var warningLineLimit: Int {
        fractionRows.count > 1 ? 1 : 2
    }
}

/// Hur fraktionerna visas i den lilla layouten (`ActivityFamily.small`), som används i CarPlay och i Smart Stack på Apple Watch.
public enum SmallActivityFractions: Equatable, Sendable {
    /// Chips med färg, ikon och kort namn, högst två per rad.
    case chips([[ActivityFraction]])
    /// Fler än fyra fraktioner: färgade ikoner på en rad och de korta namnen som text under, så att ingen fraktion döljs.
    case icons([ActivityFraction], names: String)
}

/// Den lilla layoutens texter. Den läses på avstånd och går inte att trycka på i CarPlay, så den visar bara när och vad.
extension PickupActivityContent {
    /// Högst så många chips med namn ryms i den lilla layouten, två per rad.
    static let smallMaxChips = 4

    /// Fraktionerna i den lilla layouten. Alla visas alltid med färg, ikon och text.
    public var smallFractions: SmallActivityFractions {
        guard fractions.count > Self.smallMaxChips else {
            return .chips(stride(from: 0, to: fractions.count, by: 2).map { Array(fractions[$0 ..< min($0 + 2, fractions.count)]) })
        }
        return .icons(fractions, names: fractions.map(\.short).joined(separator: ", "))
    }

    /// Raden högst upp: datumet med "ca" när det är beräknat, eller att kärlen är utställda.
    public var smallHeadline: String { placedOut ? Self.placedOutTitle : shortDate }

    /// Allt den lilla layouten visar som en mening, för VoiceOver på Apple Watch: "Ställ ut kärlen. Restavfall och Matavfall, ca måndag 9 november."
    public var smallAccessibilityLabel: String { "\(title). \(fractionNames), \(lowercasedDate)." }
}
