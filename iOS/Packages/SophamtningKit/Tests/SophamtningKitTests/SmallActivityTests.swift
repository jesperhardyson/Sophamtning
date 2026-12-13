import Testing
@testable import SophamtningKit

// Den lilla layouten i Live Activityn, som visas i CarPlay och i Smart Stack på Apple Watch.

private let names = [("rest", "Restavfall", "Rest"), ("mat", "Matavfall", "Mat"), ("papper", "Papper", "Papper"), ("plast", "Plastförpackningar", "Plast"), ("glas", "Glas", "Glas"), ("metall", "Metall", "Metall")]

private func content(_ count: Int, estimated: Bool = false, placedOut: Bool = false) -> PickupActivityContent {
    let result = PickupActivityContent(
        addressName: "Hemma",
        dateText: "Måndag 9 november",
        shortDateText: "Mån 9 nov",
        fractions: names.prefix(count).map { ActivityFraction(id: $0.0, name: $0.1, short: $0.2, color: "#111111", icon: "trash-2") },
        estimated: estimated,
        warning: "Hämtning på helgdag."
    )
    return placedOut ? result.markedPlacedOut(detail: "av Sofie · kl. 19:42") : result
}

@Test func litenRubrikÄrDatumet() {
    #expect(content(2).smallHeadline == "Mån 9 nov")
}

@Test func litenRubrikVisarCaNärDatumetÄrBeräknat() {
    #expect(content(2, estimated: true).smallHeadline == "ca mån 9 nov")
}

@Test func litenRubrikNärKärlenÄrUtställda() {
    #expect(content(2, placedOut: true).smallHeadline == "Kärlen är utställda")
}

@Test func litenLayoutVisarUppTillFyraFraktionerSomChipsTvåPerRad() {
    func ids(_ count: Int) -> [[String]]? {
        guard case .chips(let rows) = content(count).smallFractions else { return nil }
        return rows.map { $0.map(\.id) }
    }
    #expect(ids(1) == [["rest"]])
    #expect(ids(2) == [["rest", "mat"]])
    #expect(ids(3) == [["rest", "mat"], ["papper"]])
    #expect(ids(4) == [["rest", "mat"], ["papper", "plast"]])
}

@Test func litenLayoutMedFlerÄnFyraFraktionerVisarAllaIkonerOchNamn() {
    guard case .icons(let fractions, let text) = content(6).smallFractions else {
        Issue.record("Sex fraktioner ska visas som ikoner med namnen under")
        return
    }
    #expect(fractions.map(\.id) == ["rest", "mat", "papper", "plast", "glas", "metall"])
    #expect(text == "Rest, Mat, Papper, Plast, Glas, Metall")
}

@Test func litenLayoutFörVoiceOver() {
    #expect(content(2).smallAccessibilityLabel == "Ställ ut kärlen. Restavfall och Matavfall, måndag 9 november.")
    #expect(content(1, estimated: true).smallAccessibilityLabel == "Ställ ut kärlen. Restavfall, ca måndag 9 november.")
    #expect(content(1, placedOut: true).smallAccessibilityLabel == "Kärlen är utställda. Restavfall, måndag 9 november.")
}
