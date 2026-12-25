import GameRules
import SwiftUI

struct RevealScreen: View {
    let table: PublicTable
    let me: PlayerID?
    let stageHeight: CGFloat

    var body: some View {
        TableScene(table: table, me: me, shape: .reveal, showsPackets: false)
        PromptSheet(prompt: table.prompt, size: 19, minimum: 14)
            .at(195 - promptWidth / 2, 167, width: promptWidth, height: 100, alignment: .top)
        if let answer = table.answers.last {
            ForEach(Array(answer.cards.enumerated()), id: \.element.id) { index, card in
                let spot = Self.spots(answer.cards.count)[index]
                FlippingCard(card: card, order: index, width: spot.width)
                    .rotationEffect(.degrees(index.isMultiple(of: 2) ? -5 : 4))
                    .at(spot.x, spot.y)
            }
            .id(answer.id)
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 7).fill(Palette.ink).frame(width: 96, height: 28)
                    .accessibilityLabel("Name hidden")
                Text("played this").display(24)
            }
            .at(20, 616, width: 350, alignment: .top)
            HStack {
                Text("Answer \(answer.id + 1) of \(table.answerCount)").bodyText(bold: true)
                Spacer()
                progress(current: answer.id)
            }
            .at(20, stageHeight - 100, width: 350)
        } else {
            Shuffle(count: table.answerCount).at(0, 230, width: 390, height: 240, alignment: .center)
        }
    }

    /// Narrower when a name on each side reaches in towards the middle.
    private var promptWidth: CGFloat {
        switch table.seats.count {
        case ...5: 230
        case 6: 146
        default: 184
        }
    }

    /// Where each card of an answer lies. They overlap a little, but never cover any text.
    private static func spots(_ count: Int) -> [(x: CGFloat, y: CGFloat, width: CGFloat)] {
        switch count {
        case 1: [(107, 286, 176)]
        case 2: [(74, 258, 176), (166, 376, 176)]
        default: [(38, 252, 160), (192, 278, 160), (116, 416, 160)]
        }
    }

    /// Seen, open now, and still to come.
    private func progress(current: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<table.answerCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 5)
                    .fill(index < current ? Color.clear : (index == current ? Palette.pink : Palette.ink))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.cream, lineWidth: 3) }
                    .frame(width: 22, height: 28)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The packets meet in the middle and swirl, so nobody can follow one from its seat.
private struct Shuffle: View {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGathered = false
    @State private var isFanned = false

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { index in
                let turn = Double(index) / Double(count) * 360
                Packet(width: 44)
                    .rotationEffect(.degrees(isFanned ? 0 : turn))
                    .offset(offset(index))
                    .opacity(reduceMotion && !isFanned ? 0 : 1)
            }
        }
        .rotationEffect(.degrees(isFanned && !reduceMotion ? 360 : 0))
        .sensoryFeedback(.impact(weight: .light), trigger: isFanned)
        .task {
            withAnimation(.easeOut(duration: 0.4)) { isGathered = true }
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.8)) { isFanned = true }
        }
        .accessibilityElement()
        .accessibilityLabel("Shuffling the answers")
    }

    private func offset(_ index: Int) -> CGSize {
        if isFanned || reduceMotion {
            return CGSize(width: (CGFloat(index) - CGFloat(count - 1) / 2) * 38, height: 0)
        }
        let angle = Double(index) / Double(count) * 2 * .pi, reach: CGFloat = isGathered ? 14 : 170
        return CGSize(width: cos(angle) * reach, height: sin(angle) * reach)
    }
}

private struct FlippingCard: View {
    let card: Card
    let order: Int
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFaceUp = false

    var body: some View {
        CardTile(
            card: card, textSize: width < 176 ? 27 : 31, minimumSize: 18, lines: 3, iconSize: 20,
            shape: Corners.card, artSize: width < 176 ? nil : 100)
            .frame(width: width, height: width < 176 ? 150 : 216)
            .opacity(isFaceUp ? 1 : 0)
            .rotation3DEffect(.degrees(isFaceUp || reduceMotion ? 0 : 90), axis: (x: 0, y: 1, z: 0))
            .sensoryFeedback(.impact(weight: .medium), trigger: isFaceUp)
            .task {
                try? await Task.sleep(for: .milliseconds(180 * order))
                withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.36)) { isFaceUp = true }
            }
    }
}

/// Two picks, one after the other: funniest by day, then the planted answer at night.
struct VoteScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat
    @State private var selected: AnswerID?

    private var isPickingSaboteur: Bool { view.myFunniestVote != nil }
    private var isDone: Bool { view.mySaboteurVote != nil }

    var body: some View {
        Planks(wood: isPickingSaboteur ? .night : .day).at(-60, 100, width: 510, height: stageHeight)
        Text(isPickingSaboteur ? "Which one was planted?" : "Which one’s funniest?")
            .display(32, minimum: 28)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            .at(20, 46, width: 350, alignment: .top)
        ScrollView {
            VStack(spacing: 10) {
                ForEach(view.answers) { answer in row(answer) }
            }
            .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .at(12, 108, width: 366, height: stageHeight - 268)
        .sensoryFeedback(.selection, trigger: selected) { _, new in new != nil }
        // Faces of those who have finished: never a count, and never what they picked.
        HStack(spacing: 8) {
            Text("Voted").bodyText(bold: true)
            ForEach(view.seats.filter(\.isReady)) { seat in
                PlayerFace(id: seat.id, size: 32).accessibilityHidden(false)
                    .accessibilityLabel(seat.player.name)
            }
        }
        .at(20, stageHeight - 148, width: 350, height: 36, alignment: .leading)
        Button(buttonLabel) { confirm() }
            .buttonStyle(ChunkyButton())
            .disabled(selected == nil || isDone)
            .opacity(selected == nil || isDone ? 0.5 : 1)
            .at(20, stageHeight - 100, width: 350)
    }

    private var buttonLabel: String {
        if isDone { return "Waiting for the others" }
        return isPickingSaboteur ? "Accuse" : "Lock it in"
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
            HStack(spacing: 10) {
                Text("\(answer.id + 1)").display(24).foregroundStyle(isMine ? Palette.cream : Palette.ink)
                FlowLayout {
                    ForEach(answer.cards) { CardChip(card: $0) }
                    if isMine {
                        Text("Yours").bodyText(15, bold: true).foregroundStyle(Palette.cream).padding(6)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            .background {
                if isMine {
                    Corners.row.fill(Palette.ink.opacity(0.35))
                } else {
                    Corners.row.fill(Palette.cream).shadow(color: Palette.shadow, radius: 0, x: 0, y: 4)
                }
            }
            .overlay {
                if isSelected { Corners.row.stroke(Palette.pink, lineWidth: 6) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isMine || isDone)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The table top seen from close up.
private struct Planks: View {
    let wood: WoodColors

    var body: some View {
        Canvas { context, size in
            var top = Path()
            top.move(to: CGPoint(x: 0, y: 20))
            top.addQuadCurve(to: CGPoint(x: size.width, y: 20), control: CGPoint(x: size.width / 2, y: -10))
            top.addLine(to: CGPoint(x: size.width, y: size.height))
            top.addLine(to: CGPoint(x: 0, y: size.height))
            context.fill(top, with: .color(wood.light))
            for y in stride(from: CGFloat(50), to: size.height, by: 113) {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addQuadCurve(to: CGPoint(x: size.width, y: y), control: CGPoint(x: size.width / 2, y: y + 8))
                context.stroke(line, with: .color(wood.dark), lineWidth: 5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
