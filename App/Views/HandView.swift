import GameRules
import SwiftUI

/// The player's cards along the bottom edge. Tap one, or drag or flick it up, to put it in the tray.
struct HandView: View {
    let view: PlayerView
    var isLandscape = false
    var stripVisible = Metrics.stripVisible
    var canPlay = false
    /// The bottom edge of the tray on screen. A card let go above it is played.
    var trayBottom: CGFloat = 0
    var onPlay: (Card) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragging: String?
    @State private var dragOffset: CGSize = .zero
    @State private var isPastLine = false

    var body: some View {
        Group {
            if isLandscape {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: 4), spacing: 6) {
                    ForEach(view.hand) { card in
                        interactive(card) {
                            CardTile(card: card, textSize: 20, lines: 2, mark: Mark(card: card, in: view))
                                .frame(height: 74)
                        }
                    }
                }
            } else {
                VStack(spacing: stripVisible - Metrics.stripHeight) {
                    ForEach(view.hand) { card in
                        interactive(card) { strip(card) }
                    }
                }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.78),
                   value: view.hand)
        .sensoryFeedback(.selection, trigger: isPastLine) { _, isPast in isPast }
        .onChange(of: canPlay) { _, _ in endDrag() }
    }

    private func strip(_ card: Card) -> some View {
        let mark = Mark(card: card, in: view)
        return HStack(spacing: 8) {
            Text(card.text).display(23, minimum: 17).lineLimit(1)
            Spacer(minLength: 0)
            if mark != .none { MarkChip(isPlanted: mark == .planted) }
            TypeIcon(type: card.type, size: 22)
        }
        .foregroundStyle(card.type.ink)
        .padding(.horizontal, 16)
        // The part below is covered by the next strip.
        .padding(.bottom, Metrics.stripHeight - stripVisible)
        .frame(height: Metrics.stripHeight)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
                .fill(card.type.fill)
                .hardShadow(Palette.ink.opacity(0.25), y: -2)
        }
        .cardAccessibility(card, mark: mark)
    }

    private func interactive(_ card: Card, @ViewBuilder content: () -> some View) -> some View {
        let isDragging = dragging == card.id
        return content()
            .contentShape(Rectangle())
            .scaleEffect(isDragging && isPastLine ? 1.04 : 1)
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
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                dragging = card.id
                dragOffset = value.translation
                let isPast = value.location.y < trayBottom
                if isPast != isPastLine { isPastLine = isPast }
            }
            .onEnded { value in
                let isFlick = value.velocity.height < -600
                let isPlayed = canPlay && (value.location.y < trayBottom || isFlick)
                withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) { endDrag() }
                if isPlayed { onPlay(card) }
            }
    }

    private func endDrag() {
        dragging = nil
        dragOffset = .zero
        isPastLine = false
    }
}
