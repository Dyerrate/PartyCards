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
            .font(Fonts.interface(14, weight: 800))
            .foregroundStyle(.white)
            .frame(width: 74, height: 22)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 7))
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

/// An upright card. Give it a frame.
struct CardTile: View {
    let card: Card
    var textSize: CGFloat = 18
    var minimumSize: CGFloat = 15
    var lines = 3
    var iconSize: CGFloat = 15
    var shape = Corners.tableCard
    var mark = Mark.none
    /// The type's drawing, for cards at least 176 wide.
    var artSize: CGFloat?

    var body: some View {
        Text(card.text)
            .display(textSize, minimum: minimumSize)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.bottom, iconSize)
            .overlay(alignment: .bottomTrailing) {
                if let artSize {
                    Image("art-\(card.type.label.lowercased())")
                        .resizable()
                        .scaledToFit()
                        .frame(width: artSize, height: artSize)
                }
            }
            .overlay(alignment: .bottomLeading) { TypeIcon(type: card.type, size: iconSize) }
            .overlay(alignment: .bottomTrailing) {
                if mark != .none { MarkChip(isPlanted: mark == .planted) }
            }
            .padding(.horizontal, 9)
            .padding(.top, 9)
            .padding(.bottom, 12)
            .foregroundStyle(card.type.ink)
            .solid(card.type.fill, edge: card.type.edge, in: shape)
            .cardAccessibility(card, mark: mark)
    }
}

/// The same back for every type and the same size for every answer, so a packet gives
/// nothing away.
struct Packet: View {
    var width: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: width * 0.12) {
            ForEach([1, 0.65, 0.85], id: \.self) { (share: CGFloat) in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Palette.cream)
                    .frame(width: width * 0.46 * share, height: width * 0.12)
            }
        }
        .frame(width: width, height: width * 1.3)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.cream, lineWidth: 3) }
        .shadow(color: Palette.shadow, radius: 0, x: 0, y: 4)
        .accessibilityElement()
        .accessibilityLabel("Played")
    }
}

/// A card shrunk to a coloured label, for lists of answers.
struct CardChip: View {
    let card: Card
    var size: CGFloat = 18

    var body: some View {
        Text(card.text)
            .display(size, minimum: 15)
            .lineLimit(1)
            .foregroundStyle(card.type.ink)
            .padding(.horizontal, 9)
            .padding(.top, 5)
            .padding(.bottom, 7)
            .solid(card.type.fill, edge: card.type.edge, in: Corners.chip, depth: 3, drop: 0)
            .cardAccessibility(card)
    }
}

/// The paper a prompt is written on.
struct PromptSheet: View {
    let prompt: Prompt
    var size: CGFloat = 23
    var minimum: CGFloat = 19
    var tilt = -1.5

    var body: some View {
        Text(prompt.text)
            .display(size, minimum: minimum)
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .solid(Palette.cream, edge: Palette.creamEdge, in: Corners.paper, depth: 4, drop: 5)
            .rotationEffect(.degrees(tilt))
            .accessibilityAddTraits(.isHeader)
    }
}

/// The face someone plays with.
struct PlayerFace: View {
    let id: PlayerID
    let size: CGFloat
    var isFlipped = false
    @Environment(\.seatLooks) private var looks

    var body: some View {
        FaceView(face: looks.face(of: id), size: size, isFlipped: isFlipped)
            .opacity(looks.presence(of: id) == .here ? 1 : 0.4)
    }
}

struct FaceView: View {
    let face: Face
    let size: CGFloat
    var isFlipped = false

    var body: some View {
        Image(face.image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size * 130 / 120)
            .scaleEffect(x: isFlipped ? -1 : 1)
            .accessibilityHidden(true)
    }
}
