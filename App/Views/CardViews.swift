import GameRules
import SwiftUI

struct TypeIcon: View {
    let type: CardType
    let size: CGFloat

    var body: some View {
        Image(type.icon)
            .resizable()
            .frame(width: size, height: size)
            .foregroundStyle(type.ink)
            .accessibilityHidden(true)
    }
}

/// The small label on one card in every hand. It looks the same for both roles.
struct MarkChip: View {
    let isPlanted: Bool

    var body: some View {
        Text(isPlanted ? "Planted" : "Harmless")
            .font(Archivo.font(size: 14, weight: 700, width: 100))
            .foregroundStyle(Palette.paper)
            .frame(width: Metrics.chipWidth, height: 23)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 3))
    }
}

/// Which chip a card carries, if any.
enum Mark {
    case none, planted, harmless

    init(card: Card, in view: PlayerView) {
        self = card != view.markedCard ? .none : (view.isSaboteur ? .planted : .harmless)
    }

    var spoken: String {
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
            .accessibilityValue(mark.spoken)
    }
}

/// An upright card: tray, landscape hand, role screen and unmask.
struct CardTile: View {
    let card: Card
    var textSize: CGFloat = 21
    var minimumSize: CGFloat = 17
    var lines = 3
    var radius: CGFloat = 9
    var mark = Mark.none

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.text)
                .display(textSize, minimum: minimumSize)
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            HStack {
                TypeIcon(type: card.type, size: 18)
                Spacer(minLength: 0)
                if mark != .none { MarkChip(isPlanted: mark == .planted) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(card.type.ink)
        .background {
            RoundedRectangle(cornerRadius: radius).fill(card.type.fill).hardShadow()
        }
        .cardAccessibility(card, mark: mark)
    }
}

/// The same back for every type, so a face-down card gives nothing away.
struct CardBack: View {
    private let bars: [CGFloat] = [1, 0.72, 0.88, 0.46]

    var body: some View {
        GeometryReader { space in
            VStack(alignment: .leading, spacing: 9) {
                ForEach(bars, id: \.self) { width in
                    Rectangle().fill(Palette.ink).frame(width: space.size.width * width, height: 15)
                }
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 9).fill(Palette.paper).hardShadow()
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Card face down")
    }
}

/// A card shrunk to a coloured label, for lists of answers.
struct CardChip: View {
    let card: Card
    var size: CGFloat = 19

    var body: some View {
        Text(card.text)
            .display(size, minimum: 16)
            .lineLimit(1)
            .foregroundStyle(card.type.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(card.type.fill, in: RoundedRectangle(cornerRadius: 4))
            .cardAccessibility(card)
    }
}

/// The white sheet a prompt is printed on.
struct PromptSheet: View {
    let prompt: Prompt
    var size: CGFloat = 36
    var minimum: CGFloat = 26

    var body: some View {
        Text(prompt.text)
            .display(size, minimum: minimum, weight: 850)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 3).fill(Palette.paper).hardShadow(Palette.paperShadow)
            }
            .accessibilityAddTraits(.isHeader)
    }
}
