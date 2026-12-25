import CoreText
import GameRules
import SwiftUI

// Values from the designer's tokens.json. The card look is still waiting for approval, so
// colours, sizes and fonts are kept here rather than in the screens.

enum Palette {
    static let table = Color(hex: 0xF3B6C2)
    static let ink = Color(hex: 0x17110F)
    static let paper = Color(hex: 0xFFFFFF)
    static let cardShadow = ink.opacity(0.28)
    static let paperShadow = ink.opacity(0.22)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

enum Metrics {
    static let margin: CGFloat = 20
    static let handMargin: CGFloat = 10
    static let stripHeight: CGFloat = 66
    static let stripVisible: CGFloat = 47
    static let trayHeight: CGFloat = 104
    static let buttonHeight: CGFloat = 56
    static let chipWidth: CGFloat = 74
}

extension CardType {
    var label: String {
        switch self {
        case .person: "People"
        case .thing: "Things"
        case .action: "Actions"
        case .twist: "Twists"
        }
    }

    var icon: String { label.lowercased() }

    var fill: Color {
        switch self {
        case .person: Color(hex: 0x1B45C4)
        case .thing: Color(hex: 0xFFC61A)
        case .action: Color(hex: 0xCF2417)
        case .twist: Color(hex: 0x4A1B7A)
        }
    }

    var ink: Color { self == .thing ? Palette.ink : Palette.paper }
}

enum Archivo {
    /// Set once and only read after that.
    nonisolated(unsafe) private static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: "Archivo", withExtension: "ttf"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return all.first
    }()

    /// Archivo is one variable font: width 75 is Condensed, 100 is regular.
    static func font(size: CGFloat, weight: Int, width: Int) -> Font {
        guard let descriptor else {
            return .system(size: size, weight: weight >= 700 ? .heavy : .regular)
        }
        // Axis tags are four letters packed into a number.
        let axes = [0x7767_6874: weight, 0x7764_7468: width]  // "wght", "wdth"
        let varied = CTFontDescriptorCreateCopyWithAttributes(
            descriptor, [kCTFontVariationAttribute: axes] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(varied, size, nil))
    }
}

extension View {
    /// Condensed display type for cards, headlines and buttons. It keeps its size, but may
    /// shrink to `minimum` to fit.
    func display(_ size: CGFloat, minimum: CGFloat? = nil, weight: Int = 800) -> some View {
        font(Archivo.font(size: size, weight: weight, width: 75))
            .minimumScaleFactor((minimum ?? size) / size)
    }

    /// Interface type, which follows the reader's text size setting.
    func bodyText(_ size: CGFloat = 17, weight: Int = 400) -> some View {
        modifier(BodyText(size: size, weight: weight))
    }

    func hardShadow(_ color: Color = Palette.cardShadow, y: CGFloat = 3) -> some View {
        shadow(color: color, radius: 0, x: 0, y: y)
    }
}

private struct BodyText: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Int

    init(size: CGFloat, weight: Int) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(Archivo.font(size: size, weight: weight, width: 100))
    }
}

struct BarButton: ButtonStyle {
    var fill = Palette.ink
    var text = Palette.paper

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .display(23, minimum: 20)
            .lineLimit(1)
            .foregroundStyle(text)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: Metrics.buttonHeight)
            .background(fill, in: RoundedRectangle(cornerRadius: 3))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Lays views out left to right and wraps onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, CGSize(width: widest, height: y + lineHeight))
    }
}
