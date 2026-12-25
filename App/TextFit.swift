import SwiftUI
import UIKit

/// Breaks short texts into lines the way the designer's boards do: as large as fits, with the
/// lines as even as possible. Widths are measured in the display font.
@MainActor
enum TextFit {
    struct Block: Equatable {
        var size: CGFloat
        var lines: [String]
        /// Distance from the top of the card to the first line.
        var top: CGFloat = 0
    }

    private static var widths: [String: CGFloat] = [:]
    private static var cards: [String: Block] = [:]
    private static var prompts: [String: Block] = [:]

    static func width(_ text: String, _ size: CGFloat) -> CGFloat {
        if let known = widths[text] { return known * size }
        let font: UIFont = Fonts.displayFont(100).map { $0 as UIFont } ?? .systemFont(ofSize: 100, weight: .black)
        let width = (text as NSString).size(withAttributes: [.font: font]).width / 100
        widths[text] = width
        return width * size
    }

    /// The most even way to break `words` into `count` lines that pass `fits`.
    private static func evenest(_ words: [String], _ count: Int, fits: (Int, String) -> Bool) -> (lines: [String], slack: CGFloat)? {
        var best: (lines: [String], slack: CGFloat)?
        func place(_ start: Int, _ lines: [String]) {
            let left = count - lines.count
            if left == 0 {
                guard start == words.count else { return }
                let widths = lines.map { width($0, 1) }, longest = widths.max() ?? 1
                let slack = (longest - (widths.min() ?? 0)) / max(longest, 0.01)
                if best == nil || slack < best!.slack { best = (lines, slack) }
                return
            }
            let last = words.count - left + 1
            guard start < last else { return }
            for end in (start + 1)...last where left > 1 || end == words.count {
                let line = words[start..<end].joined(separator: " ")
                if fits(lines.count, line) { place(end, lines + [line]) }
            }
        }
        place(0, [])
        return best
    }

    private static func split(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Words on a card. The first line has to dodge the turned corner, whose legs are `corner` long.
    static func card(
        _ text: String, width cardWidth: CGFloat, padding: CGFloat, top: CGFloat, corner: CGFloat,
        largest: CGFloat, smallest: CGFloat, deepest: CGFloat
    ) -> Block {
        let key = "\(text)|\(cardWidth)|\(deepest)|\(largest)"
        if let known = cards[key] { return known }
        let words = split(text)
        func at(_ size: CGFloat, _ limit: CGFloat) -> (block: Block, slack: CGFloat)? {
            for start in [top, max(top, corner + 2 - size * 1.16), corner + 2 - size * 0.1] {
                for count in 1...max(1, min(words.count, 6)) {
                    if start + CGFloat(count) * size > limit { break }
                    let best = evenest(words, count) { row, line in
                        let dodges = start + CGFloat(row) * size + size * 0.16 < corner + 1
                        return width(line, size) <= cardWidth - 2 * padding - (dodges ? max(0, corner - padding + 4) : 0)
                    }
                    if let best { return (Block(size: size, lines: best.lines, top: start), best.slack) }
                }
            }
            return nil
        }
        var result = Block(size: 9, lines: words, top: top)
        search: for limit in [deepest, deepest * 1.12, deepest * 1.3] {
            var found: [(block: Block, slack: CGFloat)] = []
            for size in stride(from: largest, through: smallest, by: -0.5) {
                guard let next = at(size, limit) else { continue }
                // A slightly smaller size wins if it saves a line.
                if found.isEmpty || (next.block.lines.count < found.last!.block.lines.count && size >= found[0].block.size * 0.8) {
                    found.append(next)
                }
            }
            if let pick = found.last {
                result = pick.block
                break search
            }
        }
        if result.size == 9 {
            for size in stride(from: smallest - 0.5, through: 8, by: -0.5) {
                if let small = at(size, deepest * 1.3) {
                    result = small.block
                    break
                }
            }
        }
        cards[key] = result
        return result
    }

    /// Centred words, as large as fits the space.
    static func prompt(
        _ text: String, width room: CGFloat, height: CGFloat, largest: CGFloat, smallest: CGFloat,
        lineHeight: CGFloat = 1.08
    ) -> Block {
        let key = "\(text)|\(room)|\(height)|\(largest)"
        if let known = prompts[key] { return known }
        let words = split(text)
        var result = Block(size: smallest, lines: [text])
        search: for size in stride(from: largest, through: min(smallest, largest), by: -0.5) {
            for count in 1...max(1, min(words.count, 6)) {
                if CGFloat(count) * size * lineHeight > height { break }
                if let best = evenest(words, count, fits: { width($1, size) <= room }) {
                    result = Block(size: size, lines: best.lines)
                    break search
                }
            }
        }
        prompts[key] = result
        return result
    }

    /// One line, down to 15 points if needed, or else two even ones at the largest size. `padding`
    /// is the space around the words, as a share of their size.
    static func slip(_ text: String, largest: CGFloat, width room: CGFloat, padding: CGFloat = 0) -> Block {
        for size in stride(from: largest, through: 15, by: -0.5) where width(text, size) <= room - padding * size {
            return Block(size: size, lines: [text])
        }
        let lines = evenest(split(text), 2) { width($1, largest) <= room - padding * largest }?.lines
        return Block(size: largest, lines: lines ?? [text])
    }

    /// The cards of one answer, all in the size of the one that has to shrink the most.
    static func slips(_ cards: [(text: String, room: CGFloat)], largest: CGFloat, padding: CGFloat = 0) -> [Block] {
        let size = cards.map { slip($0.text, largest: largest, width: $0.room, padding: padding).size }.min() ?? largest
        return cards.map { card in
            let room = card.room - padding * size
            if width(card.text, size) <= room { return Block(size: size, lines: [card.text]) }
            return Block(size: size, lines: evenest(split(card.text), 2) { width($1, size) <= room }?.lines ?? [card.text])
        }
    }
}

/// Narrows a wrapped text as far as it goes without taking another line, so that no stray word is
/// left on the last one.
struct EvenLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        return narrowest(text, proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }

    private func narrowest(_ text: LayoutSubview, _ room: CGFloat?) -> CGSize {
        guard let room, room.isFinite, room > 0 else { return text.sizeThatFits(.unspecified) }
        func size(_ width: CGFloat) -> CGSize { text.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        let height = size(room).height
        var tooNarrow = room * 0.4, enough = room
        while enough - tooNarrow > 2 {
            let middle = (tooNarrow + enough) / 2
            if size(middle).height > height + 0.5 { tooNarrow = middle } else { enough = middle }
        }
        return CGSize(width: enough, height: height)
    }
}

/// Lines with an exact height, read out as one text.
struct Lines: View {
    let lines: [String]
    let size: CGFloat
    var lineHeight: CGFloat = 1.04
    var alignment = HorizontalAlignment.center

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(Fonts.display(size))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: size * lineHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: " "))
    }
}
