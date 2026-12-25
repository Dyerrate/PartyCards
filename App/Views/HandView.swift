import GameRules
import SwiftUI

/// The player's cards along the bottom edge. Tap one, or drag or flick it up, to put it on
/// the table.
struct HandView: View {
    let view: PlayerView
    var isLandscape = false
    var canPlay = false
    /// The table's near edge on the stage. A card let go above it is played.
    var tableEdge: CGFloat = 0
    var onPlay: (Card) -> Void = { _ in }

    static let stripHeight: CGFloat = 62
    static let stripVisible: CGFloat = 44
    /// Room for all seven strips. Cards that leave don't move the bottom edge.
    static let stackHeight = stripVisible * 6 + stripHeight + 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragging: String?
    @State private var dragOffset: CGSize = .zero
    @State private var isPastEdge = false

    var body: some View {
        Group {
            if isLandscape {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: 4), spacing: 6) {
                    ForEach(view.hand) { card in
                        interactive(card) {
                            CardTile(
                                card: card, textSize: 19, minimumSize: 13, lines: 2, iconSize: 18,
                                mark: Mark(card: card, in: view))
                                .frame(height: 72)
                        }
                    }
                }
            } else {
                VStack(spacing: Self.stripVisible - Self.stripHeight) {
                    ForEach(view.hand) { card in
                        interactive(card) { strip(card) }
                    }
                }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.7),
                   value: view.hand)
        .sensoryFeedback(.selection, trigger: isPastEdge) { _, isPast in isPast }
        .onChange(of: canPlay) { _, _ in endDrag() }
    }

    private func strip(_ card: Card) -> some View {
        let mark = Mark(card: card, in: view)
        return HStack(spacing: 8) {
            Text(card.text).display(21, minimum: 16).lineLimit(1)
            Spacer(minLength: 0)
            if mark != .none { MarkChip(isPlanted: mark == .planted) }
            TypeIcon(type: card.type, size: 20)
        }
        .foregroundStyle(card.type.ink)
        .padding(.horizontal, 14)
        // The part below is covered by the next strip.
        .padding(.bottom, 16)
        .frame(height: Self.stripHeight)
        .background {
            Corners.strip
                .fill(card.type.fill)
                .overlay(alignment: .top) {
                    Corners.strip.strokeBorder(.white.opacity(0.3), lineWidth: 3).mask(alignment: .top) {
                        Rectangle().frame(height: 14)
                    }
                }
                .compositingGroup()
                .shadow(color: Palette.shadow, radius: 0, x: 0, y: -3)
        }
        .cardAccessibility(card, mark: mark)
    }

    private func interactive(_ card: Card, @ViewBuilder content: () -> some View) -> some View {
        let isDragging = dragging == card.id
        return content()
            .contentShape(Rectangle())
            .scaleEffect(isDragging && isPastEdge ? 1.04 : 1)
            .offset(isDragging ? dragOffset : .zero)
            .zIndex(isDragging ? 1 : 0)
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

/// Drops over the hand while the screen is being shared or recorded. It is the same cloth
/// and the same words whatever the player's role.
struct HandCover: View {
    let onShowAnyway: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("Your hand is covered").display(30, minimum: 22)
            Text("Your screen looks like it’s being shared or recorded, so everyone could see your cards.")
                .bodyText()
            Button("Show anyway", action: onShowAnyway).buttonStyle(ChunkyButton(isPrimary: false))
        }
        .foregroundStyle(Palette.cream)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.cover)
        .overlay(alignment: .top) { Rectangle().fill(Palette.pinkEdge).frame(height: 14) }
    }
}
