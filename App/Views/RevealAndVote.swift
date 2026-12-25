import GameRules
import SwiftUI

struct RevealScreen: View {
    let view: PlayerView

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PromptSheet(prompt: view.prompt, size: 26, minimum: 20).padding(.top, 14)
            if let answer = view.answers.last {
                VStack(spacing: 10) {
                    ForEach(Array(answer.cards.enumerated()), id: \.element.id) { index, card in
                        FlippingCard(card: card, order: index)
                            .rotationEffect(.degrees(index.isMultiple(of: 2) ? -1.5 : 1))
                    }
                }
                .id(answer.id)
                .padding(.top, 36)
                HStack(spacing: 10) {
                    Rectangle().fill(Palette.ink).frame(width: 92, height: 26)
                        .accessibilityLabel("Name hidden")
                    Text("played this").bodyText(19, weight: 600)
                }
                .padding(.top, 24)
                Spacer(minLength: 12)
                HStack {
                    Text("Answer \(answer.id + 1) of \(view.answerCount)").bodyText(weight: 600)
                    Spacer()
                    progress(current: answer.id)
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 16)
    }

    /// Small backs: outlined when seen, black for this one, white for those still to come.
    private func progress(current: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<view.answerCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .fill(index < current ? Color.clear : (index == current ? Palette.ink : Palette.paper))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.ink, lineWidth: 2) }
                    .frame(width: 24, height: 34)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct FlippingCard: View {
    let card: Card
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFaceUp = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Text(card.text).display(50, minimum: 34, weight: 850).lineLimit(3)
            Spacer(minLength: 0)
            TypeIcon(type: card.type, size: 30)
        }
        .foregroundStyle(card.type.ink)
        .padding(18)
        .background { RoundedRectangle(cornerRadius: 12).fill(card.type.fill).hardShadow() }
        .cardAccessibility(card)
        .opacity(isFaceUp ? 1 : 0)
        .rotation3DEffect(.degrees(isFaceUp || reduceMotion ? 0 : 90), axis: (x: 0, y: 1, z: 0))
        .sensoryFeedback(.impact(weight: .medium), trigger: isFaceUp)
        .task {
            try? await Task.sleep(for: .milliseconds(180 * order))
            withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.36)) { isFaceUp = true }
        }
    }
}

/// Two picks, one after the other: funniest on pink, then saboteur on black.
struct VoteScreen: View {
    let model: GameModel
    let view: PlayerView
    @State private var selected: AnswerID?

    private var isPickingSaboteur: Bool { view.myFunniestVote != nil }
    private var isDone: Bool { view.mySaboteurVote != nil }
    private var text: Color { isPickingSaboteur ? Palette.paper : Palette.ink }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isPickingSaboteur ? "Which one was planted?" : "Which one’s funniest?")
                .display(50, minimum: 34, weight: 900)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(view.answers) { answer in row(answer) }
                }
                .padding(4)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button(buttonLabel) { confirm() }
                .buttonStyle(BarButton(
                    fill: isPickingSaboteur ? Palette.paper : Palette.ink,
                    text: isPickingSaboteur ? Palette.ink : Palette.paper))
                .disabled(selected == nil || isDone)
                .opacity(selected == nil || isDone ? 0.45 : 1)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: selected) { _, new in new != nil }
    }

    private var buttonLabel: String {
        if isDone { return "Waiting for the others" }
        return isPickingSaboteur ? "Accuse" : "Vote funniest"
    }

    private func confirm() {
        guard let pick = selected else { return }
        if isPickingSaboteur {
            model.voteSaboteur(pick)
        } else {
            model.voteFunniest(pick)
            selected = nil
        }
    }

    private func row(_ answer: Answer) -> some View {
        let isMine = answer.id == view.myAnswer
        let isSelected = answer.id == selected
        return Button { selected = answer.id } label: {
            FlowLayout {
                ForEach(answer.cards) { CardChip(card: $0) }
                if isMine {
                    Text("Yours").bodyText(15, weight: 600).foregroundStyle(text).padding(6)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(isMine ? Color.clear : Palette.paper, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.ink, lineWidth: 5)
                    if isPickingSaboteur {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.table, lineWidth: 4).padding(-4)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isMine || isDone)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
