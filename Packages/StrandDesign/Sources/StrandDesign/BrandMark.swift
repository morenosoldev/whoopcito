import SwiftUI

// MARK: - Flame colours

/// The colours of the Pulso flame, matching the app icon.
public enum PulsoFlame {
    public static let red    = Color(hex: "#FF0844")
    public static let orange = Color(hex: "#FF5B14")
    public static let amber  = Color(hex: "#FFC23C")
    public static let gold   = Color(hex: "#FFD86B")
    public static let tongue = Color(hex: "#FF6A00")
    public static let core   = Color(hex: "#FFF5C4")
    public static let ash    = Color(hex: "#1C080C")
}

// MARK: - BrandMark
//
// The Pulso identity glyph, the same three-layer flame as the app icon, on a dark ember disc.
// Everything scales from `size`.

public struct BrandMark: View {

    /// Edge length of the square mark; everything scales from this.
    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle().fill(PulsoFlame.ash)
            FlameLayer(part: .outer)
                .fill(LinearGradient(colors: [PulsoFlame.red, PulsoFlame.orange, PulsoFlame.amber],
                                     startPoint: .bottom, endPoint: .top))
            FlameLayer(part: .inner)
                .fill(LinearGradient(colors: [PulsoFlame.tongue, PulsoFlame.gold],
                                     startPoint: .bottom, endPoint: .top))
            FlameLayer(part: .core)
                .fill(PulsoFlame.core)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Pulso"))
        .accessibilityAddTraits(.isImage)
    }
}

/// One layer of the flame, drawn in the icon artwork's 1024-point space and inset to sit inside the disc.
private struct FlameLayer: Shape {
    enum Part { case outer, inner, core }
    let part: Part

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 1024 * 0.82
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + (x - 512) * scale, y: rect.midY + (y - 515) * scale)
        }
        var path = Path()
        func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addCurve(to: p(x, y), control1: p(a, b), control2: p(c, d))
        }
        switch part {
        case .outer:
            path.move(to: p(560, 100))
            curve(570, 270, 820, 390, 820, 630)
            curve(820, 810, 680, 930, 512, 930)
            curve(340, 930, 204, 810, 204, 630)
            curve(204, 500, 270, 400, 360, 320)
            curve(355, 420, 390, 480, 450, 500)
            curve(400, 330, 450, 190, 560, 100)
        case .inner:
            path.move(to: p(545, 450))
            curve(560, 560, 680, 610, 680, 735)
            curve(680, 835, 605, 895, 515, 895)
            curve(420, 895, 350, 830, 350, 740)
            curve(350, 660, 390, 610, 440, 570)
            curve(440, 630, 465, 665, 500, 675)
            curve(475, 590, 490, 510, 545, 450)
        case .core:
            path.move(to: p(525, 660))
            curve(545, 725, 605, 755, 605, 815)
            curve(605, 865, 565, 895, 515, 895)
            curve(465, 895, 425, 862, 425, 815)
            curve(425, 765, 500, 735, 525, 660)
        }
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 28)
        }
    }
    .padding(48)
    .frame(width: 420, height: 460)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
