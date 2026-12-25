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
        let key = "\(text)|\(cardWidth)|\(deepest)"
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

    /// One line, or two even ones if it is too long.
    static func slip(_ text: String, size: CGFloat, width room: CGFloat) -> [String] {
        if width(text, size) <= room { return [text] }
        return evenest(split(text), 2) { width($1, size) <= room }?.lines ?? [text]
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
