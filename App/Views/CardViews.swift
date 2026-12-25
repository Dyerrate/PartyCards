import GameRules
import SwiftUI

extension Card {
    /// The drawing on this card: the deck's choice, or a steady pick from its ID.
    var picture: Int { art.map { min(max($0, 0), 3) } ?? id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % 4 }
    var image: String { "art-\(type.label.lowercased())-\(picture)" }

    /// The top of the drawing's solid part, so long words push it down.
    fileprivate var pictureTop: CGFloat {
        switch type {
        case .person: [0, 6, 16, 26][picture]
        case .thing: [0, 0, 26, 0][picture]
        case .action: [10, 2, 3, 22][picture]
        case .twist: [24, 16, 5, 4][picture]
        }
    }

    /// Some drawings are cut at their right edge and have to reach the edge of the card.
    fileprivate var bleeds: Bool {
        switch type {
        case .person: picture < 2
        case .thing: false
        case .action: true
        case .twist: picture != 1
        }
    }

    /// Where a hand strip looks: the centre and height of the slice, on a 200 point drawing.
    fileprivate var focus: (x: CGFloat, y: CGFloat, height: CGFloat) {
        switch type {
        case .person: [(96, 126, 104), (106, 108, 84), (98, 110, 104), (100, 84, 104)][picture]
        case .thing: [(98, 120, 104), (112, 80, 120), (100, 98, 100), (100, 86, 120)][picture]
        case .action: [(70, 110, 120), (92, 100, 120), (92, 100, 125), (100, 84, 100)][picture]
        case .twist: [(66, 72, 120), (154, 44, 90), (46, 82, 120), (104, 70, 110)][picture]
        }
    }
}

/// Which chip a card carries, if any.
enum Mark {
    case none, planted, harmless

    init(card: Card, in view: PlayerView) {
        self = card != view.markedCard ? .none : (view.isSaboteur ? .planted : .harmless)
    }

    var word: String {
        switch self {
        case .none: ""
        case .planted: "Planted"
        case .harmless: "Harmless"
        }
    }
}

extension View {
    /// Reads a card out as "type, text", with its chip if it has one.
    func cardAccessibility(_ card: Card, mark: Mark = .none) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel("\(card.type.label), \(card.text)")
            .accessibilityValue(mark.word)
    }
}

// MARK: Shapes

/// A card with its top right corner folded away.
struct FoldedCard: InsettableShape {
    var radius: CGFloat
    var corner: CGFloat
    var inset: CGFloat = 0

    func inset(by amount: CGFloat) -> FoldedCard {
        var copy = self
        copy.inset += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let i = inset, k = i * 0.4142, r = max(radius - i, 2), right = rect.width - i, bottom = rect.height - i
        let a = rect.width - corner - k, b = corner + k, j: CGFloat = 2.5
        return Path { path in
            path.move(to: CGPoint(x: i + r, y: i))
            path.addLine(to: CGPoint(x: a - j, y: i))
            path.addQuadCurve(to: CGPoint(x: a + j * 0.7, y: i + j * 0.7), control: CGPoint(x: a, y: i))
            path.addLine(to: CGPoint(x: right - j * 0.7, y: b - j * 0.7))
            path.addQuadCurve(to: CGPoint(x: right, y: b + j), control: CGPoint(x: right, y: b))
            path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: i, y: bottom), radius: r)
            path.addArc(tangent1End: CGPoint(x: i, y: bottom), tangent2End: CGPoint(x: i, y: i), radius: r)
            path.addArc(tangent1End: CGPoint(x: i, y: i), tangent2End: CGPoint(x: right, y: i), radius: r)
            path.closeSubpath()
        }
        .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// The turned corner itself: the card's black back, with the type's icon.
private struct TurnedCorner: View {
    let type: CardType
    let leg: CGFloat
    let edge: CGFloat
    let iconSize: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            triangle(0).fill(Palette.paper)
            triangle(edge).fill(Palette.ink)
            TypeIcon(type: type, size: iconSize, color: type.fill)
                .position(x: edge + iconSize * 0.5 + leg * 0.05, y: leg - edge - iconSize * 0.5 - leg * 0.05)
        }
        .frame(width: leg, height: leg)
    }

    private func triangle(_ o: CGFloat) -> Path {
        let q = max(4, leg * 0.14) - o * 0.6
        return Path { path in
            path.move(to: CGPoint(x: o, y: o * 2.414))
            path.addLine(to: CGPoint(x: o, y: leg - o - q))
            path.addQuadCurve(to: CGPoint(x: o + q, y: leg - o), control: CGPoint(x: o, y: leg - o))
            path.addLine(to: CGPoint(x: leg - o * 2.414, y: leg - o))
            path.closeSubpath()
        }
    }
}

/// The window behind each picture.
struct CoffinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let middle = rect.midX, w = rect.width, shoulder = rect.minY + rect.height * 0.26
        return Path { path in
            path.addLines([
                CGPoint(x: middle - w * 0.3, y: rect.minY), CGPoint(x: middle + w * 0.3, y: rect.minY),
                CGPoint(x: rect.maxX, y: shoulder), CGPoint(x: middle + w * 0.27, y: rect.maxY),
                CGPoint(x: middle - w * 0.27, y: rect.maxY), CGPoint(x: rect.minX, y: shoulder),
            ])
            path.closeSubpath()
        }
    }
}

/// One swipe of a black marker, with a dry end.
struct CensorBar: View {
    var body: some View {
        Canvas { context, size in
            let k = size.height / 24, w = size.width
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y * k) }
            var bar = Path()
            bar.move(to: p(1.5 * k, 1.5))
            bar.addQuadCurve(to: p(w - 3 * k, 1), control: p(w * 0.4, -0.6))
            // Not `addLines`, which starts a new shape and leaves the bar in two pieces.
            for corner in [p(w - 0.5 * k, 5), p(w - 4.5 * k, 7.5), p(w, 10), p(w, 16), p(w - 3 * k, 18.5), p(w - 1.2 * k, 22.6)] {
                bar.addLine(to: corner)
            }
            bar.addQuadCurve(to: p(2 * k, 23), control: p(w * 0.55, 24.8))
            bar.addLine(to: p(0.4 * k, 12))
            bar.closeSubpath()
            context.fill(bar, with: .color(Palette.ink))
            var shine = Path()
            shine.move(to: p(4 * k, 4))
            shine.addQuadCurve(to: p(w * 0.72, 3.6), control: p(w * 0.4, 2.4))
            shine.addQuadCurve(to: p(4 * k, 6), control: p(w * 0.4, 4.2))
            context.fill(shine, with: .color(Palette.cream.opacity(0.16)))
        }
    }
}

// MARK: Pieces of a card

struct TypeIcon: View {
    let type: CardType
    let size: CGFloat
    var color = Palette.ink

    var body: some View {
        Image(type.icon)
            .resizable()
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// A black toe tag on one card in every hand. Always the same size, whichever word it carries.
struct MarkChip: View {
    let mark: Mark
    var height: CGFloat = 22

    static let width: CGFloat = 88

    var body: some View {
        ZStack {
            Path { path in
                let w = Self.width, h = height, m = height / 2
                path.move(to: CGPoint(x: 0, y: m))
                path.addLine(to: CGPoint(x: 9, y: 0))
                path.addLine(to: CGPoint(x: w - 5, y: 0))
                path.addQuadCurve(to: CGPoint(x: w, y: 5), control: CGPoint(x: w, y: 0))
                path.addLine(to: CGPoint(x: w, y: h - 5))
                path.addQuadCurve(to: CGPoint(x: w - 5, y: h), control: CGPoint(x: w, y: h))
                path.addLine(to: CGPoint(x: 9, y: h))
                path.closeSubpath()
            }
            .fill(Palette.ink)
            Circle().fill(Palette.brass).frame(width: 6, height: 6)
                .overlay { Circle().fill(Palette.ink).frame(width: 2.6, height: 2.6) }
                .position(x: 11, y: height / 2)
            Text(mark.word)
                .font(Fonts.display(13))
                .foregroundStyle(Palette.cream)
                .position(x: 17 + (Self.width - 21) / 2, y: height / 2 - 0.5)
        }
        .frame(width: Self.width, height: height)
    }
}

/// The stock every card is cut from: paper edge, black border, coloured face.
private struct Stock: View {
    let type: CardType
    let shape: FoldedCard
    let edge: CGFloat
    let border: CGFloat
    var drop = CGSize(width: 0, height: 4)

    var body: some View {
        ZStack {
            shape.fill(Palette.shadow).offset(drop)
            shape.fill(Palette.paper)
            shape.inset(by: edge).fill(Palette.ink)
            shape.inset(by: edge + border).fill(type.surface)
        }
    }
}

/// A whole card, five by seven.
struct CardView: View {
    let card: Card
    let width: CGFloat
    var mark = Mark.none

    var body: some View {
        let w = width, h = (w * 1.4).rounded(), corner = max(29, w * 0.215).rounded()
        let edge = max(1.5, w * 0.011), border = max(2.5, w * 0.02), i = edge + border
        let padding = i + w * (w > 130 ? 0.05 : 0.03)
        let text = TextFit.card(
            card.text, width: w, padding: padding, top: padding - w * 0.012, corner: corner,
            largest: (w * 0.148).rounded(), smallest: 13, deepest: h * 0.4)
        let textEnd = text.top + CGFloat(text.lines.count) * text.size
        let full = w - 2 * i + 2
        let art = min(full, max(w * 0.62, (h - i - textEnd - 1) / (0.92 - card.pictureTop / 200)))
        CardFace(
            card: card, mark: mark, width: w, height: h, shape: FoldedCard(radius: w * 0.062, corner: corner),
            edge: edge, border: border, text: text, padding: padding, windowTop: max(h * 0.405, textEnd + w * 0.025),
            windowBottom: h * 0.98, windowWidth: w * 0.84, rim: w * 0.025, art: art,
            artX: art < full ? w - i + 1 - art : i - 1, artY: h - i - art * 0.92, corner: corner,
            iconSize: corner * 0.45 - edge + 0.8, drop: CGSize(width: 0, height: w * 0.028),
            chip: CGPoint(x: i + w * 0.03, y: i + w * 0.03))
    }
}

/// A shorter card, 116 by 162, for the lid. Its words are never under 15 points.
struct LidCard: View {
    let card: Card
    var mark = Mark.none
    static let size = CGSize(width: 116, height: 162)

    var body: some View {
        let w = Self.size.width, h = Self.size.height, i: CGFloat = 4
        let text = TextFit.card(
            card.text, width: w, padding: 9, top: 9, corner: 27, largest: 18, smallest: 15, deepest: h * 0.46)
        let textEnd = text.top + CGFloat(text.lines.count) * text.size
        let windowTop = max(h * 0.42, textEnd + 5)
        let art = min(w - 2 * i, (h - i - windowTop + (text.lines.count < 4 ? 12 : -4)) / 0.92)
        let isSmall = art < w - 2 * i - 8, right = w - i - art
        CardFace(
            card: card, mark: mark, width: w, height: h, shape: FoldedCard(radius: 8, corner: 27), edge: 1.5, border: 2.5,
            text: text, padding: 9, windowTop: windowTop, windowBottom: h * 1.02, windowWidth: w * 0.86, rim: 3,
            art: art, artX: isSmall ? (card.bleeds ? right : (right + i) / 2) : i, artY: h - i - art * 0.92,
            corner: 27, iconSize: 12, drop: CGSize(width: 2, height: 5), chip: CGPoint(x: 7, y: 8))
    }
}

private struct CardFace: View {
    let card: Card
    let mark: Mark
    let width, height: CGFloat
    let shape: FoldedCard
    let edge, border: CGFloat
    let text: TextFit.Block
    let padding, windowTop, windowBottom, windowWidth, rim, art, artX, artY, corner, iconSize: CGFloat
    let drop: CGSize
    let chip: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            Stock(type: card.type, shape: shape, edge: edge, border: border, drop: drop)
            ZStack(alignment: .topLeading) {
                CoffinShape().fill(card.type.deep)
                    .at((width - windowWidth) / 2, windowTop, width: windowWidth, height: windowBottom - windowTop)
                CoffinShape().fill(card.type.window)
                    .at((width - windowWidth) / 2 + rim, windowTop + rim, width: windowWidth - 2 * rim, height: windowBottom - windowTop - 2 * rim)
                Image(card.image).resizable().at(artX, artY, width: art, height: art)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(shape.inset(by: edge + border))
            TurnedCorner(type: card.type, leg: corner, edge: edge, iconSize: iconSize).at(width - corner, 0)
            Lines(lines: text.lines, size: text.size, lineHeight: 1, alignment: .leading)
                .foregroundStyle(Palette.ink)
                .at(padding, text.top)
            if mark != .none { MarkChip(mark: mark).at(chip.x, height - chip.y - 22) }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .cardAccessibility(card, mark: mark)
    }
}

/// A card in the hand, 374 by 62. The next one covers its last 18 points.
struct HandStrip: View {
    let card: Card
    var mark = Mark.none
    static let size = CGSize(width: 374, height: 62)

    private struct Plan {
        var size: CGFloat = 12
        /// The chip drops below the words when a long card leaves it no room.
        var isStacked = false
        var picture: CGFloat = 48
    }

    private var plan: Plan {
        let w = Self.size.width, pad: CGFloat = 14, text = card.text
        func largest(_ room: CGFloat, _ low: CGFloat) -> CGFloat? {
            stride(from: 21, through: low, by: -0.5).first { TextFit.width(text, $0) <= room }
        }
        var plan = Plan(), least: CGFloat
        // The layout depends on the words alone, never on which chip it is.
        if mark != .none {
            if let size = largest(w - pad - 62 - MarkChip.width - 14, 18) {
                plan.size = size
                least = 62
            } else if let size = largest(w - pad - 40 - MarkChip.width - 12, 16) {
                plan.size = size
                least = 40
            } else {
                plan.isStacked = true
                least = 48
                plan.size = min(16, largest(w - pad - least - 6, 12) ?? 12)
            }
        } else {
            least = [78, 64].first { TextFit.width(text, 16) <= w - pad - $0 - 6 } ?? 48
            plan.size = largest(w - pad - least - 6, 12) ?? 12
        }
        var used = pad + TextFit.width(text, plan.size) + (mark != .none && !plan.isStacked ? MarkChip.width + 8 : 0)
        if plan.isStacked { used = max(used, pad + MarkChip.width) }
        plan.picture = max(least, min(112, w - used - 6))
        return plan
    }

    var body: some View {
        let plan = plan, w = Self.size.width, h = Self.size.height
        let shape = FoldedCard(radius: 11, corner: 36), left = w - plan.picture
        let focus = card.focus, middle = left + plan.picture * 0.5 - 6.5
        let zoom = card.bleeds ? max(40 / focus.height, (w - 4 - middle) / (200 - focus.x)) : 40 / focus.height
        ZStack(alignment: .topLeading) {
            Stock(type: card.type, shape: shape, edge: 2, border: 3)
            ZStack(alignment: .topLeading) {
                window(left).fill(card.type.deep)
                window(left + 3).fill(card.type.edge)
                Image(card.image).resizable()
                    .at(middle - focus.x * zoom, max(25 - focus.y * zoom, 58 - 200 * zoom), width: 200 * zoom, height: 200 * zoom)
                    .frame(width: w, height: h, alignment: .topLeading)
                    .clipShape(window(left + 3))
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipShape(shape.inset(by: 5))
            TurnedCorner(type: card.type, leg: 36, edge: 2, iconSize: 15).at(w - 36, 0)
            HStack(spacing: 8) {
                Text(card.text).font(Fonts.display(plan.size)).lineLimit(1).fixedSize()
                if mark != .none, !plan.isStacked { MarkChip(mark: mark) }
            }
            .foregroundStyle(Palette.ink)
            .at(14, plan.isStacked ? 7 : 5, height: plan.isStacked ? 16 : 39, alignment: .leading)
            if plan.isStacked { MarkChip(mark: mark, height: 16).at(12, 26) }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .cardAccessibility(card, mark: mark)
    }

    private func window(_ x: CGFloat) -> Path {
        Path { path in
            path.addLines([
                CGPoint(x: x, y: 17), CGPoint(x: x, y: 47), CGPoint(x: x + 24, y: 66), CGPoint(x: 374, y: 66),
                CGPoint(x: 374, y: -2), CGPoint(x: x + 24, y: -2),
            ])
            path.closeSubpath()
        }
    }
}

/// A card cut short for landscape, where height is scarce.
struct ShortCard: View {
    let card: Card
    let width: CGFloat
    let height: CGFloat
    /// How much of the top belongs to the words.
    var wordsHeight: CGFloat = 50
    var mark = Mark.none

    var body: some View {
        let shape = FoldedCard(radius: 10, corner: 28)
        let text = words
        let top = max(wordsHeight, text.top + CGFloat(text.lines.count) * text.size) + 4
        let art = max(36, min(width * 0.86, height < 100 ? height - top : width * 0.8))
        ZStack(alignment: .topLeading) {
            Stock(type: card.type, shape: shape, edge: 2, border: 2.5)
            ZStack(alignment: .topLeading) {
                CoffinShape().fill(card.type.deep).at(width * 0.07, top, width: width * 0.86, height: height * 1.4)
                Image(card.image).resizable()
                    .at(card.bleeds ? width - 5 - art : (width - art) / 2, height < 100 ? height - 4 - art * 0.92 : top + 2,
                        width: art, height: art)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(shape.inset(by: 4.5))
            TurnedCorner(type: card.type, leg: 28, edge: 2, iconSize: 12).at(width - 28, 0)
            Lines(lines: text.lines, size: text.size, lineHeight: 1, alignment: .leading)
                .foregroundStyle(Palette.ink)
                .at(10, text.top)
            if mark != .none { MarkChip(mark: mark).at(width - MarkChip.width - 5, chipTop) }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .cardAccessibility(card, mark: mark)
    }

    private var chipTop: CGFloat { wordsHeight - 16 }

    /// The words, as large as they can be without running under the chip of a marked card.
    private var words: TextFit.Block {
        func fit(_ largest: CGFloat) -> TextFit.Block {
            TextFit.card(
                card.text, width: width, padding: 10, top: 7, corner: 28, largest: largest,
                smallest: mark == .none ? 13 : 12, deepest: wordsHeight)
        }
        guard mark != .none else { return fit(18) }
        func isClear(_ text: TextFit.Block) -> Bool {
            text.lines.enumerated().allSatisfy { row, line in
                text.top + CGFloat(row + 1) * text.size <= chipTop - 2
                    || 10 + TextFit.width(line, text.size) <= width - MarkChip.width - 9
            }
        }
        for size in stride(from: CGFloat(18), through: 12, by: -0.5) {
            let text = fit(size)
            if isClear(text) { return text }
        }
        return TextFit.card(
            card.text, width: width, padding: 10, top: 7, corner: 28, largest: 12, smallest: 10, deepest: chipTop - 2)
    }
}

struct CardBack: View {
    let width: CGFloat

    var body: some View {
        Image("card-back").resizable().frame(width: width, height: width * 252 / 176).accessibilityHidden(true)
    }
}

/// A sealed envelope. The same size for every answer, so it gives nothing away.
struct Packet: View {
    var width: CGFloat = 26

    var body: some View {
        Image("card-packet")
            .resizable()
            .frame(width: width * 1.02, height: width * 0.83)
            .accessibilityElement()
            .accessibilityLabel("Played")
    }
}

/// One part of an answer in a list: a black tab with the type's icon, then the words.
struct Slip: View {
    let card: Card
    /// The largest size. Words shrink a little before they take a second line.
    var largest: CGFloat = 17
    var room: CGFloat = 262
    /// Set when the size has been settled together with the other cards of an answer.
    var words: TextFit.Block?

    /// How much of the text size goes to the space around the words.
    static let padding: CGFloat = 2.85

    var body: some View {
        let words = words ?? TextFit.slip(card.text, largest: largest, width: room, padding: Self.padding)
        let lines = words.lines, size = words.size, cut = size * 0.62
        HStack(alignment: .top, spacing: 0) {
            TypeIcon(type: card.type, size: size * 0.95, color: card.type.fill)
                .padding(.top, size * 0.33)
                .frame(width: size * 1.6)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Palette.ink)
            Lines(lines: lines, size: size, lineHeight: 1.12, alignment: .leading)
                .foregroundStyle(Palette.ink)
                .padding(.leading, size * 0.5)
                .padding(.trailing, size * 0.75)
                .padding(.top, size * 0.3)
                .padding(.bottom, size * 0.36)
        }
        .fixedSize()
        .background(card.type.fill)
        .overlay(alignment: .topTrailing) {
            Path { path in
                path.addLines([.zero, CGPoint(x: 0, y: cut), CGPoint(x: cut, y: cut)])
                path.closeSubpath()
            }
            .fill(Palette.ink)
            .frame(width: cut, height: cut)
        }
        .clipShape(SlipShape(cut: cut))
        .cardAccessibility(card)
    }

    private struct SlipShape: Shape {
        let cut: CGFloat

        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX + 7, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
                path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: 7)
                path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: 7)
                path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: 7)
                path.closeSubpath()
            }
        }
    }
}

// MARK: Paper and brass

/// Thick paper with a black mourning border.
struct Paper<Content: View>: View {
    var margin: CGFloat = 5
    var line: CGFloat = 3
    var hasCorners = false
    /// Leaves the lower corners plain, for a black foot.
    var hasFoot = false
    var drop: CGFloat = 9
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(line)
            .background {
                if hasCorners {
                    ForEach(hasFoot ? 0..<2 : 0..<4, id: \.self) { index in
                        Image("part-paper-corner").resizable().frame(width: 26, height: 26)
                            .scaleEffect(x: index % 2 == 0 ? 1 : -1, y: index < 2 ? 1 : -1)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing][index])
                            .padding(line - 1)
                    }
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.ink, lineWidth: line).allowsHitTesting(false) }
            .padding(margin)
            .foregroundStyle(Palette.ink)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 6))
            .background { RoundedRectangle(cornerRadius: 6).fill(Palette.paperEdge).offset(y: 3) }
            .background { RoundedRectangle(cornerRadius: 6).fill(Palette.shadow).offset(y: drop) }
    }
}

/// The prompt, printed as an order of service.
struct PromptPaper: View {
    let prompt: Prompt
    let width: CGFloat
    let height: CGFloat
    var largest: CGFloat = 20
    var smallest: CGFloat = 12
    var hasHeading = false

    var body: some View {
        let words = TextFit.prompt(
            prompt.text, width: width - (hasHeading ? 68 : 34), height: height - (hasHeading ? 66 : 28),
            largest: largest, smallest: smallest)
        Paper(margin: hasHeading ? 6 : 4, line: hasHeading ? 3 : 2.5, hasCorners: true, drop: hasHeading ? 8 : 6) {
            VStack(spacing: 10) {
                if hasHeading {
                    HStack(spacing: 10) {
                        Rectangle().frame(width: 26, height: 2)
                        Text("Order of service").font(Fonts.interface(14, weight: 600)).foregroundStyle(Palette.mutedInk)
                        Rectangle().frame(width: 26, height: 2)
                    }
                    .accessibilityHidden(true)
                }
                Lines(lines: words.lines, size: words.size, lineHeight: 1.08)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A notice in a black border. Its black foot says what to do.
struct NoticeCard: View {
    let title: String
    let text: String
    var foot: String?
    var titleSize: CGFloat = 34
    var textSize: CGFloat = 16

    var body: some View {
        Paper(hasCorners: true, hasFoot: foot != nil) {
            VStack(spacing: 0) {
                VStack(spacing: 9) {
                    let words = TextFit.prompt(title, width: 280, height: titleSize * 2.2, largest: titleSize, smallest: 22, lineHeight: 1.02)
                    Lines(lines: words.lines, size: words.size, lineHeight: 1.02).accessibilityAddTraits(.isHeader)
                    EvenLines { Text(text).bodyText(textSize).lineSpacing(1) }
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 16)
                if let foot {
                    Text(foot)
                        .bodyText(bold: true)
                        .foregroundStyle(Palette.cream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Palette.ink)
                }
            }
            .multilineTextAlignment(.center)
        }
    }
}

/// A name engraved on brass.
struct NamePlate: View {
    let name: String
    var size: CGFloat = 15
    var minimumWidth: CGFloat = 0
    /// A longer name shrinks to stay inside this.
    var maximumWidth: CGFloat = 200
    var isDim = false

    var body: some View {
        let padding: CGFloat = size >= 15 ? 14 : 12, room = maximumWidth - 2 * padding
        let shrink = min(1, room / max(1, TextFit.width(name, size)))
        Text(name)
            .font(Fonts.display(size * shrink))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, padding)
            .frame(minWidth: minimumWidth)
            .frame(height: 22)
            .background {
                RoundedRectangle(cornerRadius: 5).fill(isDim
                    ? AnyShapeStyle(Color(hex: 0x907D35))
                    : AnyShapeStyle(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom)))
            }
            .overlay {
                HStack {
                    Circle().frame(width: 4, height: 4)
                    Spacer()
                    Circle().frame(width: 4, height: 4)
                }
                .foregroundStyle(Color(hex: 0x855515))
                .padding(.horizontal, 5)
            }
            .background { RoundedRectangle(cornerRadius: 5).fill(isDim ? Color(hex: 0x554725) : Palette.brassLo).offset(y: 2) }
            .background { RoundedRectangle(cornerRadius: 5).fill(Palette.shadow).offset(y: 5) }
    }
}

// MARK: Characters

/// Someone from the chest up. The picture is cut flat below, so always hide that edge.
struct Figure: View {
    let face: Face
    var mood = Face.Mood.idle
    let width: CGFloat
    var isFlipped = false

    var body: some View {
        Image(face.image(mood))
            .resizable()
            .frame(width: width, height: width * 1.1)
            .scaleEffect(x: isFlipped ? -1 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Just a head, for small sizes.
struct Head: View {
    let id: PlayerID
    let size: CGFloat
    @Environment(\.seatLooks) private var looks

    var body: some View {
        Image(looks.face(of: id).head)
            .resizable()
            .frame(width: size, height: size)
            .opacity(looks.presence(of: id) == .here ? 1 : 0.5)
            .accessibilityHidden(true)
    }
}

/// Someone in an oval frame on the wall.
struct Portrait: View {
    /// Nil is an empty frame.
    let face: Face?
    var mood = Face.Mood.idle
    let width: CGFloat
    /// A black bar over the eyes, for a face someone else has.
    var isTaken = false

    var body: some View {
        // Drawn on the frame's own 220 by 290 grid.
        let k = width / 220, isLarge = width > 120
        let size: CGFloat = (isLarge ? 0.76 : 0.98) * 200 * k, bottom: CGFloat = (isLarge ? 242 : 272) * k
        ZStack(alignment: .topLeading) {
            if let face {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(hex: 0x7E3F6E), Palette.velvetLo], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Figure(face: face, mood: mood, width: size).offset(x: 110 * k - size / 2, y: bottom - size * 1.1)
                }
                .frame(width: 220 * k, height: 290 * k, alignment: .topLeading)
                .clipShape(Ellipse().path(in: CGRect(x: 42 * k, y: 60 * k, width: 136 * k, height: 180 * k)))
                Image("prop-frame").resizable()
                if isTaken {
                    RoundedRectangle(cornerRadius: 2).fill(Palette.ink).at(46 * k, 121 * k, width: 126 * k, height: 28 * k)
                }
            } else {
                Image("prop-frame-empty").resizable()
            }
        }
        .frame(width: width, height: width * 290 / 220)
        .accessibilityHidden(true)
    }
}
