import Testing
@testable import SophamtningDesign

@Test func testKroppensGronaFargArFraktionensFarg() {
    #expect(FractionBinShade.shade(for: FractionBinShade.base) == 0)
}

@Test func testMorkareGronDelBlirMorkare() throws {
    let shade = try #require(FractionBinShade.shade(for: 0x0D5E39))
    #expect(shade < 0)
}

@Test func testHjulenBehallerSinFarg() {
    #expect(FractionBinShade.shade(for: 0x4A4F54) == nil)
    #expect(FractionBinShade.shade(for: 0x62686C) == nil)
}

@Test func testAllaGronaDelarFarFraktionensFarg() {
    // Inget grönt får bli kvar på ett kärl i en annan fraktions färg.
    for part in BinArtwork.lidParts + BinArtwork.bodyParts {
        let g = (part.hex >> 8) & 0xFF, r = (part.hex >> 16) & 0xFF
        if g > r + 0x30 { #expect(FractionBinShade.shade(for: part.hex) != nil) }
    }
}
