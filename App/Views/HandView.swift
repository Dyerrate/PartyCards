import GameRules
import SwiftUI

/// The player's cards along the bottom edge. Tap one, or drag or flick it up, to put it on the lid.
struct HandView: View {
    let view: PlayerView
    let stageHeight: CGFloat
    var isLandscape = false
    var canPlay = false
    var onPlay: (Card) -> Void = { _ in }

    /// How much of each strip shows above the next one.
    static let visible: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragging: String?
    @State private var dragOffset: CGSize = .zero
    @State private var isPastEdge = false

    /// A card let go above this is played.
    private var tableEdge: CGFloat { isLandscape ? 250 : stageHeight - 330 }

    /// Where the hand starts, for a given number of cards.
    static func top(_ count: Int, stageHeight: CGFloat) -> CGFloat {
        stageHeight + 6 - visible * CGFloat(count - 1) - HandStrip.size.height
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(view.hand.enumerated()), id: \.element.id) { index, card in
                let spot = isLandscape ? tile(index)
                    : CGPoint(x: 8, y: Self.top(view.hand.count, stageHeight: stageHeight) + CGFloat(index) * Self.visible)
                interactive(card) {
                    if isLandscape {
                        ShortCard(card: card, width: 175, height: 134, mark: Mark(card: card, in: view))
                    } else {
                        HandStrip(card: card, mark: Mark(card: card, in: view))
                    }
                }
                .at(spot.x, spot.y)
                .zIndex(dragging == card.id ? 100 : Double(index))
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.7),
                   value: view.hand)
        .thud(.selection, trigger: isPastEdge) { _, isPast in isPast }
        .onChange(of: canPlay) { _, _ in endDrag() }
    }

    /// A back row and a front row in landscape, both centred.
    private func tile(_ index: Int) -> CGPoint {
        let count = view.hand.count, back = count > 4 ? (count + 1) / 2 : count
        let isFront = index >= back, inRow = isFront ? count - back : back
        let place = isFront ? index - back : index, step: CGFloat = 175 + 8.6
        let x = 422 - (CGFloat(inRow) * step - 8.6) / 2 + CGFloat(place) * step
        return CGPoint(x: x, y: count > 4 ? (isFront ? 319 : 268) : 296)
    }

    private func interactive(_ card: Card, @ViewBuilder content: () -> some View) -> some View {
        let isDragging = dragging == card.id
        return content()
            .contentShape(Rectangle())
            .scaleEffect(isDragging && isPastEdge ? 1.04 : 1)
            .offset(isDragging ? dragOffset : .zero)
            .onTapGesture {
                if canPlay { onPlay(card) }
            }
            .gesture(drag(card), including: canPlay ? .all : .subviews)
            .accessibilityAddTraits(canPlay ? .isButton : [])
            .accessibilityAction {
                if canPlay { onPlay(card) }
            }
    }

    private func drag(_ card: Card) -> some Gesture {
        // Stage coordinates, so distances are right at every screen size.
        DragGesture(minimumDistance: 8, coordinateSpace: .named("stage"))
            .onChanged { value in
                dragging = card.id
                dragOffset = value.translation
                let isPast = value.location.y < tableEdge
                if isPast != isPastEdge { isPastEdge = isPast }
            }
            .onEnded { value in
                let isFlick = value.velocity.height < -600
                let isPlayed = canPlay && (value.location.y < tableEdge || isFlick)
                withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) { endDrag() }
                if isPlayed { onPlay(card) }
            }
    }

    private func endDrag() {
        dragging = nil
        dragOffset = .zero
        isPastEdge = false
    }
}

/// Drops over the player's secrets while the screen is being shared or recorded. It is the same
/// cloth and the same words whatever the role.
struct HandCover: View {
    let stageHeight: CGFloat
    var isLandscape = false
    let onShowAnyway: () -> Void

    var body: some View {
        if isLandscape {
            Palette.velvet
                .overlay(alignment: .top) { Rectangle().fill(Palette.brass).frame(height: 5) }
                .at(-60, 244, width: 964, height: 200)
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Decency, please.").font(Fonts.display(28))
                    Text("Your screen is being shared or recorded, so we’ve covered your cards.").bodyText(15)
                }
                Button("Show anyway", action: onShowAnyway).buttonStyle(PlateButton(metal: .paper, height: 50)).frame(width: 220)
            }
            .at(80, 266, width: 684)
        } else {
            Picture("part-pall", 0, stageHeight - 514, 390, 520, isFullWidth: true)
            VStack(spacing: 14) {
                Lines(lines: ["Decency,", "please."], size: 50).accessibilityAddTraits(.isHeader)
                Text("Your screen is being shared or recorded, so we’ve covered your cards. Otherwise everyone could see them.")
                    .bodyText(17)
                Button("Show anyway", action: onShowAnyway)
                    .buttonStyle(PlateButton(metal: .paper))
                    .frame(width: 270)
                    .padding(.top, 14)
                Text("The candle’s still burning, so be quick.").bodyText(bold: true)
            }
            .multilineTextAlignment(.center)
            .at(30, stageHeight - 422, width: 330, alignment: .top)
        }
    }
}
