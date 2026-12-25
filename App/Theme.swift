import CoreText
import GameRules
import SharedPlay
import SwiftUI

// Values from the designer's tokens.json, version 3.

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

enum Palette {
    static let ink = Color(hex: 0x1B1114)
    static let cream = Color(hex: 0xFFF0CF)
    static let paper = Color(hex: 0xFFF8E6)
    static let paperEdge = Color(hex: 0xD8C294)
    static let paperLine = Color(hex: 0xE3D0A4)
    static let mutedInk = Color(hex: 0x5A4038)
    static let room = Color(hex: 0x12443C)
    static let roomLo = Color(hex: 0x0A2C28)
    static let night = Color(hex: 0x161B3A)
    static let nightHi = Color(hex: 0x2A3163)
    static let moon = Color(hex: 0xA9B6F2)
    static let woodEdge = Color(hex: 0x36130A)
    static let velvet = Color(hex: 0x6B2148)
    static let velvetLo = Color(hex: 0x431230)
    static let brass = Color(hex: 0xF0B73F)
    static let brassHi = Color(hex: 0xFFDB85)
    static let brassLo = Color(hex: 0xA96B14)
    static let flame = Color(hex: 0xFF9A3D)
    /// Rare: the ring round a pick, and the line under a lifted censor bar.
    static let lip = Color(hex: 0xFF6F86)
    static let gain = Color(hex: 0x7A2313)
    /// A zero, and a wrong guess.
    static let nothing = Color(hex: 0x6A5344)
    static let ledgerLine = Color(hex: 0xE6D3A8)
    /// Every shadow is one hard, flat shape. Never blurred.
    static let shadow = ink.opacity(0.32)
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
        case .person: Color(hex: 0x86C5EA)
        case .thing: Color(hex: 0xB9D450)
        case .action: Color(hex: 0xF4785A)
        case .twist: Color(hex: 0xC3A6F5)
        }
    }

    var edge: Color {
        switch self {
        case .person: Color(hex: 0x4A8DB8)
        case .thing: Color(hex: 0x7F9A25)
        case .action: Color(hex: 0xB8452A)
        case .twist: Color(hex: 0x8766C4)
        }
    }

    var light: Color {
        switch self {
        case .person: Color(hex: 0xB9E1F7)
        case .thing: Color(hex: 0xDCEB95)
        case .action: Color(hex: 0xFFAB92)
        case .twist: Color(hex: 0xE0CFFD)
        }
    }

    var deep: Color {
        switch self {
        case .person: Color(hex: 0x1F4E73)
        case .thing: Color(hex: 0x47590E)
        case .action: Color(hex: 0x7A2313)
        case .twist: Color(hex: 0x472D7E)
        }
    }

    var surface: LinearGradient {
        LinearGradient(
            stops: [.init(color: light, location: 0), .init(color: fill, location: 0.55)],
            startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 1))
    }

    var window: LinearGradient {
        LinearGradient(colors: [edge, deep], startPoint: .topLeading, endPoint: UnitPoint(x: 0.4, y: 1))
    }
}

/// The eight faces. A role or a secret must never change how one looks.
enum Face: String, CaseIterable {
    case toad, goose, mole, possum, badger, pig, raccoon, owl

    /// Everyone at the table shares a mood unless the round is over, so a face never gives
    /// anything away.
    enum Mood: String {
        case idle, smug, shock, laugh
    }

    func image(_ mood: Mood) -> String { "character-\(rawValue)-\(mood.rawValue)" }
    var head: String { "character-\(rawValue)-face" }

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

    var line: String {
        switch self {
        case .toad: "Still owed forty dollars."
        case .goose: "Coping beautifully."
        case .mole: "Paid by the hour."
        case .possum: "Thought we were all pretending."
        case .badger: "The next one, technically."
        case .pig: "Came for the buffet."
        case .raccoon: "Already has the silver."
        case .owl: "Saw everything. Will discuss."
        }
    }
}

/// Everyone's face, and who has dropped out.
struct SeatLooks: Equatable {
    private var faces: [PlayerID: Face] = [:]
    private var presence: [PlayerID: Person.Presence] = [:]

    init() {}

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
    nonisolated(unsafe) private static let display = descriptor("Caprasimo")
    nonisolated(unsafe) private static let interface = descriptor("Figtree")

    private static func descriptor(_ file: String) -> CTFontDescriptor? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "ttf"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return all.first
    }

    static func displayFont(_ size: CGFloat) -> CTFont? {
        display.map { CTFontCreateWithFontDescriptor($0, size, nil) }
    }

    static func display(_ size: CGFloat) -> Font {
        displayFont(size).map { Font($0) } ?? .system(size: size, weight: .black, design: .serif)
    }

    static func interface(_ size: CGFloat, weight: Int) -> Font {
        guard let interface else { return .system(size: size, weight: weight >= 800 ? .heavy : .semibold) }
        // Figtree is a variable font. The key is the axis tag "wght" packed into a number.
        let varied = CTFontDescriptorCreateCopyWithAttributes(
            interface, [kCTFontVariationAttribute: [0x7767_6874: weight]] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(varied, size, nil))
    }
}

extension View {
    /// Caprasimo, for anything said out loud. It may shrink to `minimum` to fit.
    func display(_ size: CGFloat, minimum: CGFloat? = nil) -> some View {
        font(Fonts.display(size)).minimumScaleFactor((minimum ?? size) / size)
    }

    /// Figtree, for the small print. It follows the reader's text size setting.
    func bodyText(_ size: CGFloat = 16, bold: Bool = false) -> some View {
        modifier(BodyText(size: size, weight: bold ? 800 : 600))
    }

    /// Places a view on the stage by its top left corner, as the artboards do.
    func at(
        _ x: CGFloat, _ y: CGFloat, width: CGFloat? = nil, height: CGFloat? = nil,
        alignment: Alignment = .topLeading
    ) -> some View {
        frame(width: width, height: height, alignment: alignment).offset(x: x, y: y)
    }

    /// A tap felt in the hand, unless the player turned that off in Settings.
    func thud<Value: Equatable>(
        _ feedback: SensoryFeedback, trigger: Value, when isDue: @escaping (Value, Value) -> Bool = { _, _ in true }
    ) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { old, new in
            Preferences.hasHaptics && isDue(old, new)
        }
    }
}

/// What the player chose in Settings.
enum Preferences {
    static let hapticsKey = "haptics", coversHandKey = "coversHand"
    static var hasHaptics: Bool { UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true }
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

/// Small print in which the names of buttons, written between pairs of asterisks, stand out. The
/// app's variable font has no bold for Markdown to find, so each part gets its own.
struct MarkedText: View {
    private let text: String
    @ScaledMetric private var size: CGFloat

    init(_ text: String, size: CGFloat = 16) {
        self.text = text
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        var words = AttributedString()
        for (index, part) in text.components(separatedBy: "**").enumerated() {
            var run = AttributedString(part)
            run.font = Fonts.interface(size, weight: index.isMultiple(of: 2) ? 600 : 800)
            words += run
        }
        return Text(words)
    }
}

/// An engraved plate: brass for the main thing to do, paper for anything else.
struct PlateButton: ButtonStyle {
    enum Metal { case brass, paper }
    var metal = Metal.brass
    var height: CGFloat = 56
    /// How much room the label may take before it shrinks.
    var padding: CGFloat = 30
    /// The screws or stars at the ends. A small plate has no room for them.
    var hasScrews = true

    func makeBody(configuration: Configuration) -> some View {
        let isBrass = metal == .brass, shape = RoundedRectangle(cornerRadius: 9)
        let depth: CGFloat = configuration.isPressed ? 1 : 4
        configuration.label
            .display(height >= 50 ? 24 : 19, minimum: 13)
            .lineLimit(1)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, padding)
            .frame(maxWidth: .infinity)
            .frame(height: height - 4)
            .background {
                shape.fill(LinearGradient(
                    colors: isBrass ? [Color(hex: 0xF8CB66), Palette.brass] : [Palette.paper, Palette.cream],
                    startPoint: .top, endPoint: .bottom))
                shape.inset(by: 1).stroke(
                    LinearGradient(
                        colors: [isBrass ? Color(hex: 0xFFECBF) : .white, .clear], startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.2)), lineWidth: 2)
                Engraving(isBrass: isBrass, hasScrews: hasScrews)
            }
            .background { shape.fill(isBrass ? Palette.brassLo : Color(hex: 0xD4AE72)).offset(y: depth) }
            .background { shape.inset(by: 1).fill(Palette.shadow).offset(y: depth + 5) }
            .offset(y: 4 - depth)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
    }

    /// The line round the edge, with a screw or a star at each end.
    private struct Engraving: View {
        let isBrass: Bool
        let hasScrews: Bool

        var body: some View {
            Canvas { context, size in
                let line = GraphicsContext.Shading.color(Color(hex: isBrass ? 0xC48824 : 0xD0A768))
                let i: CGFloat = 5, q: CGFloat = 7, w = size.width, h = size.height
                var path = Path()
                path.move(to: CGPoint(x: i + q, y: i))
                path.addLine(to: CGPoint(x: w - i - q, y: i))
                path.addQuadCurve(to: CGPoint(x: w - i, y: i + q), control: CGPoint(x: w - i - q, y: i + q))
                path.addLine(to: CGPoint(x: w - i, y: h - i - q))
                path.addQuadCurve(to: CGPoint(x: w - i - q, y: h - i), control: CGPoint(x: w - i - q, y: h - i - q))
                path.addLine(to: CGPoint(x: i + q, y: h - i))
                path.addQuadCurve(to: CGPoint(x: i, y: h - i - q), control: CGPoint(x: i + q, y: h - i - q))
                path.addLine(to: CGPoint(x: i, y: i + q))
                path.addQuadCurve(to: CGPoint(x: i + q, y: i), control: CGPoint(x: i + q, y: i + q))
                context.stroke(path, with: line, lineWidth: 2)
                for x in hasScrews ? [16, w - 16] : [] {
                    if isBrass {
                        func disc(_ y: CGFloat, _ r: CGFloat) -> Path {
                            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                        }
                        context.fill(disc(h / 2 + 1, 5.5), with: .color(Palette.brassLo))
                        context.fill(disc(h / 2 + 0.2, 4.6), with: .color(Palette.brassHi))
                        var slot = Path()
                        slot.move(to: CGPoint(x: x - 2.6, y: h / 2 + 2.2))
                        slot.addLine(to: CGPoint(x: x + 2.6, y: h / 2 - 1.8))
                        context.stroke(slot, with: .color(Color(hex: 0x7E5014)), lineWidth: 2)
                    } else {
                        var star = Path()
                        star.move(to: CGPoint(x: x, y: h / 2 - 6))
                        for corner in [CGPoint(x: 6, y: 0), CGPoint(x: 0, y: 6), CGPoint(x: -6, y: 0), CGPoint(x: 0, y: -6)] {
                            star.addQuadCurve(
                                to: CGPoint(x: x + corner.x, y: h / 2 + corner.y), control: CGPoint(x: x, y: h / 2))
                        }
                        context.fill(star, with: line)
                    }
                }
            }
        }
    }
}

/// A plain word that can be tapped, at least 44 points tall.
struct WordButton: View {
    let title: String
    var isUnderlined = false
    let action: () -> Void

    init(_ title: String, isUnderlined: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isUnderlined = isUnderlined
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .bodyText(bold: true)
                .foregroundStyle(Palette.cream)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) {
                    if isUnderlined { Rectangle().fill(Palette.brass).frame(height: 2) }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: isUnderlined ? .center : .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Fits an artboard to the whole screen. Its content is laid out in artboard points and scaled,
/// so positions can be copied straight from the design on every iPhone size.
struct Stage<Content: View>: View {
    var width: CGFloat = 390
    var height: CGFloat = 844
    /// Receives the height available in artboard points: `height`, or a little more on a tall phone.
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { screen in
            let scale = min(screen.size.width / width, screen.size.height / height)
            let stageHeight = max(height, screen.size.height / scale)
            ZStack(alignment: .topLeading) { content(stageHeight) }
                .frame(width: width, height: stageHeight, alignment: .topLeading)
                .environment(\.stageBleed, max(0, (screen.size.width / scale - width) / 2))
                .coordinateSpace(.named("stage"))
                .scaleEffect(scale, anchor: .top)
                .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
        }
        .ignoresSafeArea()
        .foregroundStyle(Palette.cream)
        // Positions are fixed, so the very largest text sizes would overlap.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

private struct StageBleedKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// How far the screen reaches past each side of the stage, on phones with a squarer shape.
    var stageBleed: CGFloat {
        get { self[StageBleedKey.self] }
        set { self[StageBleedKey.self] = newValue }
    }
}

/// The wallpaper behind everything. Night falls for anything about the saboteur.
struct Room: View {
    var isNight = false
    var isLandscape = false

    var body: some View {
        // An overlay, so the picture's own size can't push the layout about.
        (isNight ? Palette.night : Palette.room)
            .overlay {
                Image(isLandscape ? "room-landscape-day" : (isNight ? "room-portrait-night" : "room-portrait-day"))
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// One of the designer's pictures, placed as on its artboard.
struct Picture: View {
    let name: String
    let x, y, width, height: CGFloat
    var isFlipped = false
    /// Stretches a picture as wide as the artboard to both edges of the screen.
    var isFullWidth = false
    @Environment(\.stageBleed) private var bleed

    init(
        _ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
        isFlipped: Bool = false, isFullWidth: Bool = false
    ) {
        self.name = name
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.isFlipped = isFlipped
        self.isFullWidth = isFullWidth
    }

    var body: some View {
        let extra = isFullWidth ? bleed : 0
        Image(name)
            .resizable()
            .scaleEffect(x: isFlipped ? -1 : 1)
            .at(x - extra, y, width: width + 2 * extra, height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A picture placed by its top left corner and width. Its height follows.
struct Prop: View {
    let name: String
    let x, y, width: CGFloat

    init(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
        self.name = "prop-\(name)"
        self.x = x
        self.y = y
        self.width = width
    }

    var body: some View {
        Image(name)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .at(x, y, width: width)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The head of the lid seen from close up. `top` is where its far edge lies.
struct LidTop: View {
    let top: CGFloat
    var isNight = false

    var body: some View {
        // Taller than the picture's own 746 when it has to start high on a tall phone.
        Picture(isNight ? "part-tabletop-night" : "part-tabletop-day", 0, top - 10, 390, 790, isFullWidth: true)
    }
}

/// Quiet ground for words over the wallpaper.
struct Shade: View {
    var height: CGFloat
    var strength = 0.6

    var body: some View {
        LinearGradient(
            stops: [.init(color: Palette.roomLo.opacity(strength), location: 0.55), .init(color: Palette.roomLo.opacity(0), location: 1)],
            startPoint: .top, endPoint: .bottom)
            .frame(width: 510, height: height + 60)
            .offset(x: -60, y: -60)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
