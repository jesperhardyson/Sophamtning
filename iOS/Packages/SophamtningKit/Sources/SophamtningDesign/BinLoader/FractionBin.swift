import SwiftUI

/// Kärlet stilla och stängt, i en fraktions färg. Samma bild som kärlet i tomt läge, men de gröna delarna ritas i den
/// givna färgen med samma ljus och skugga, och hjulen behåller sin grå färg. Bara dekoration: dold för VoiceOver.
public struct FractionBin: View {
    let color: Color
    let width: CGFloat

    public init(color: Color, width: CGFloat) {
        self.color = color
        self.width = width
    }

    /// Kärlets del av SVG:ns viewBox, i lokala koordinater: från lockets handtag till hjulens underkant. Ytan ovanför är
    /// till för fraktionen som faller i slingan och behövs inte här.
    static let visible: ClosedRange<CGFloat> = 148...545

    /// Kärlets höjd för en given bredd, från locket till hjulen.
    public static func height(forWidth width: CGFloat) -> CGFloat {
        width * (visible.upperBound - visible.lowerBound) / BinArtwork.viewBox.width
    }

    public var body: some View {
        let box = BinArtwork.viewBox
        let scale = width / box.width
        ZStack(alignment: .topLeading) {
            parts(BinArtwork.bodyParts)
            parts(BinArtwork.lidParts)
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .scaleEffect(scale, anchor: .topLeading)
        .offset(y: -Self.visible.lowerBound * scale)
        .frame(width: width, height: Self.height(forWidth: width), alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func parts(_ parts: [BinArtwork.Part]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(parts.indices, id: \.self) { index in
                let part = parts[index]
                if let shade = FractionBinShade.shade(for: part.hex) {
                    BinPartShape(path: part.path).fill(color)
                    BinPartShape(path: part.path).fill(shade < 0 ? Color.black.opacity(-shade) : Color.white.opacity(shade))
                } else {
                    BinPartShape(path: part.path).fill(part.color)
                }
            }
        }
        .frame(width: BinArtwork.viewBox.width, height: BinArtwork.viewBox.height, alignment: .topLeading)
    }
}

/// Hur mycket ljusare eller mörkare en grön del av kärlet är än kroppens gröna färg (0x179E61). Negativt är mörkare.
/// Delar som inte är gröna, som hjulen, ger `nil` och ritas i sin egen färg.
enum FractionBinShade {
    static let base: UInt32 = 0x179E61

    static func shade(for hex: UInt32) -> Double? {
        let (r, g, b) = channels(hex)
        guard g > r + 0.1, g > b + 0.05 else { return nil }
        let ratio = luminance(hex) / luminance(base)
        return max(-0.6, min(0.4, ratio - 1))
    }

    private static func channels(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    private static func luminance(_ hex: UInt32) -> Double {
        let (r, g, b) = channels(hex)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}
