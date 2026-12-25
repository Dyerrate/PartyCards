import CoreText
import GameRules
import SharedPlay
import SwiftUI

// Values from the designer's tokens.json, version 2.

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

enum Palette {
    static let room = Color(hex: 0x1F5650)
    static let roomDeep = Color(hex: 0x123A38)
    static let roomGlow = Color(hex: 0x2F7A6C)
    static let night = Color(hex: 0x0E2430)
    static let spotlight = Color(hex: 0x2C5566)
    static let ink = Color(hex: 0x1E1512)
    static let cream = Color(hex: 0xFFF3D9)
    static let creamEdge = Color(hex: 0xDDC79A)
    static let pink = Color(hex: 0xFF86A3)
    static let pinkEdge = Color(hex: 0xD95578)
    static let cover = Color(hex: 0xB23A56)
    static let points = Color(hex: 0xFFD36B)
    static let shadow = Color(hex: 0x140A06).opacity(0.35)
}

struct WoodColors {
    let light, dark, grain, rim: Color
    static let day = WoodColors(
        light: Color(hex: 0xD98E4A), dark: Color(hex: 0xA9602A),
        grain: Color(hex: 0x7A3F1A), rim: Color(hex: 0x5A2B10))
    static let night = WoodColors(
        light: Color(hex: 0x7B5A4A), dark: Color(hex: 0x4C3532),
        grain: Color(hex: 0x2E2024), rim: Color(hex: 0x1F1519))
}

/// Slightly uneven corners, clockwise from the top left.
enum Corners {
    static let card = shape(14, 18, 13, 17)
    static let button = shape(16, 19, 15, 18)
    static let tableCard = shape(12, 15, 11, 14)
    static let paper = shape(10, 14, 11, 15)
    static let row = shape(14, 17, 13, 16)
    static let chip = shape(8, 10, 8, 9)
    static let strip = shape(16, 19, 0, 0)

    private static func shape(
        _ topLeft: CGFloat, _ topRight: CGFloat, _ bottomRight: CGFloat, _ bottomLeft: CGFloat
    ) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeft, bottomLeadingRadius: bottomLeft,
            bottomTrailingRadius: bottomRight, topTrailingRadius: topRight)
    }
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

    var icon: String { "icon-\(label.lowercased())" }

    var fill: Color {
        switch self {
        case .person: Color(hex: 0x2F6BE0)
        case .thing: Color(hex: 0xFFC42E)
        case .action: Color(hex: 0xCF3A26)
        case .twist: Color(hex: 0x7A3FB5)
        }
    }

    var edge: Color {
        switch self {
        case .person: Color(hex: 0x1D4AAE)
        case .thing: Color(hex: 0xDB9612)
        case .action: Color(hex: 0x9C2718)
        case .twist: Color(hex: 0x582A88)
        }
    }

    var ink: Color { self == .thing ? Palette.ink : .white }
}

/// The eight faces. A role or a secret must never change how one looks.
enum Face: String, CaseIterable {
    case toad, goose, mole, possum, badger, pig, raccoon, owl

    var image: String { "character-\(rawValue)" }

    var label: String {
        switch self {
        case .toad: "Toad"
        case .goose: "Widow"
        case .mole: "Undertaker"
        case .possum: "Possum"
        case .badger: "Husband"
        case .pig: "Pig"
        case .raccoon: "Raccoon"
        case .owl: "Owl"
        }
    }
}

/// Everyone's face, and who has dropped out.
struct SeatLooks: Equatable {
    private var faces: [PlayerID: Face] = [:]
    private var presence: [PlayerID: Person.Presence] = [:]

    init() {}

    /// A one-phone game gives faces out in seat order.
    init(seats: [PublicTable.Seat]) {
        for (seat, face) in zip(seats, Face.allCases) { faces[seat.id] = face }
    }

    init(people: [Person]) {
        for person in people {
            faces[person.id] = Face(rawValue: person.face)
            presence[person.id] = person.presence
        }
    }

    func face(of id: PlayerID) -> Face { faces[id] ?? .toad }
    func presence(of id: PlayerID) -> Person.Presence { presence[id] ?? .here }
}

private struct SeatLooksKey: EnvironmentKey {
    static var defaultValue: SeatLooks { SeatLooks() }
}

extension EnvironmentValues {
    var seatLooks: SeatLooks {
        get { self[SeatLooksKey.self] }
        set { self[SeatLooksKey.self] = newValue }
    }
}

enum Fonts {
    // Set once and only read after that.
    nonisolated(unsafe) private static let display = descriptor("LilitaOne")
    nonisolated(unsafe) private static let interface = descriptor("Nunito")

    private static func descriptor(_ file: String) -> CTFontDescriptor? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "ttf"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return all.first
    }

    static func display(_ size: CGFloat) -> Font {
        guard let display else { return .system(size: size, weight: .black, design: .rounded) }
        return Font(CTFontCreateWithFontDescriptor(display, size, nil))
    }

    static func interface(_ size: CGFloat, weight: Int) -> Font {
        guard let interface else {
            return .system(size: size, weight: weight >= 800 ? .heavy : .semibold, design: .rounded)
        }
        // Nunito is a variable font. The key is the axis tag "wght" packed into a number.
        let varied = CTFontDescriptorCreateCopyWithAttributes(
            interface, [kCTFontVariationAttribute: [0x7767_6874: weight]] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(varied, size, nil))
    }
}

extension View {
    /// Lilita One, for cards, headlines, names and buttons. It may shrink to `minimum` to fit.
    func display(_ size: CGFloat, minimum: CGFloat? = nil) -> some View {
        font(Fonts.display(size)).minimumScaleFactor((minimum ?? size) / size)
    }

    /// Nunito, for everything else. It follows the reader's text size setting.
    func bodyText(_ size: CGFloat = 16, bold: Bool = false) -> some View {
        modifier(BodyText(size: size, weight: bold ? 800 : 600))
    }

    /// A solid object: a darker lower edge inside it and a hard shadow below.
    func solid(
        _ fill: Color, edge: Color, in shape: UnevenRoundedRectangle, depth: CGFloat = 5, drop: CGFloat = 4
    ) -> some View {
        background {
            ZStack {
                shape.fill(edge)
                shape.fill(fill).padding(.bottom, depth)
            }
            .compositingGroup()
            .shadow(color: Palette.shadow, radius: 0, x: 0, y: drop)
        }
    }

    /// Places a view on the stage by its top left corner, as the artboards do.
    func at(
        _ x: CGFloat, _ y: CGFloat, width: CGFloat? = nil, height: CGFloat? = nil,
        alignment: Alignment = .topLeading
    ) -> some View {
        frame(width: width, height: height, alignment: alignment).offset(x: x, y: y)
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
        content.font(Fonts.interface(size, weight: weight))
    }
}

struct ChunkyButton: ButtonStyle {
    var isPrimary = true
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .display(24, minimum: 20)
            .lineLimit(1)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 18)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, minHeight: height)
            .solid(
                isPrimary ? Palette.pink : Palette.cream,
                edge: isPrimary ? Palette.pinkEdge : Palette.creamEdge,
                in: Corners.button, drop: isPressed ? 1 : 4)
            .offset(y: isPressed ? 3 : 0)
    }
}

/// Fits an artboard to the screen. Its content is laid out in artboard points and scaled, so
/// positions can be copied straight from the design on every iPhone size.
struct Stage<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    /// Receives the height available in artboard points: `height`, or more on a tall phone.
    @ViewBuilder let content: (CGFloat) -> Content

    static var space: NamedCoordinateSpace { .named("stage") }

    var body: some View {
        GeometryReader { screen in
            let scale = min(screen.size.width / width, screen.size.height / height)
            let stageHeight = max(height, screen.size.height / scale)
            ZStack(alignment: .topLeading) { content(stageHeight) }
                .frame(width: width, height: stageHeight, alignment: .topLeading)
                .coordinateSpace(Self.space)
                .scaleEffect(scale, anchor: .top)
                .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
        }
        // Positions are fixed, so the very largest text sizes would overlap.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Lays views out left to right and wraps onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    /// Space between lines. The same as `spacing` unless set.
    var lineSpacing: CGFloat?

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
                y += lineHeight + (lineSpacing ?? spacing)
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
