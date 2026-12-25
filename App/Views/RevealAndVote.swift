import GameRules
import SwiftUI

struct RevealScreen: View {
    let table: PublicTable
    let me: PlayerID?
    let stageHeight: CGFloat

    var body: some View {
        // Everyone laughs at every answer, so no face can point to its author.
        TableScene(table: table, me: me, mood: table.answers.isEmpty ? .idle : .laugh)
        PromptPaper(prompt: table.prompt, width: 172, height: 104, largest: 17)
            // Clear of the name plate of a single guest, who sits a little lower.
            .at(109, table.seats.count == 2 ? 206 : 193)
        if let answer = table.answers.last {
            ForEach(Array(answer.cards.enumerated()), id: \.element.id) { index, card in
                let spot = Self.spots(answer.cards.count)[index]
                FlippingCard(card: card, order: index, width: spot.width)
                    .rotationEffect(.degrees(spot.tilt))
                    .at(spot.x, spot.y)
            }
            .id(answer.id)
            HStack(spacing: 12) {
                CensorBar().frame(width: 122, height: 30).accessibilityElement().accessibilityLabel("Name hidden")
                Text("played this").font(Fonts.display(24))
            }
            .foregroundStyle(Palette.ink)
            .frame(width: 300, height: 46)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 5))
            .background { RoundedRectangle(cornerRadius: 5).fill(Palette.paperEdge).offset(y: 3) }
            .background { RoundedRectangle(cornerRadius: 5).fill(Palette.shadow).offset(y: 8) }
            .rotationEffect(.degrees(-1))
            .at(45, stageHeight - 132)
            HStack(spacing: 16) {
                Tally(current: answer.id, count: table.answerCount)
                Text("Answer \(answer.id + 1) of \(table.answerCount)").bodyText(bold: true)
            }
            .at(20, stageHeight - 70, width: 350, height: 30, alignment: .center)
        } else {
            Shuffle(count: table.answerCount).at(0, 360, width: 390, height: 240, alignment: .center)
        }
    }

    /// Where each card of an answer lies. They overlap a little, but never cover any words or names.
    private static func spots(_ count: Int) -> [(x: CGFloat, y: CGFloat, width: CGFloat, tilt: Double)] {
        switch count {
        case 1: [(90, 368, 210, -2)]
        case 2: [(12, 360, 200, -4), (178, 408, 200, 3)]
        default: [(25, 322, 162, -2.5), (203, 322, 162, 2.5), (114, 474, 162, -1)]
        }
    }
}

/// Little coffins, one per answer: paper for the ones seen, brass for this one, shut for the rest.
private struct Tally: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                CoffinShape()
                    .fill(index < current ? Palette.cream : (index == current ? Palette.brass : Palette.woodEdge))
                    .overlay {
                        CoffinShape().stroke(
                            index == current ? Palette.brassHi : Palette.cream,
                            style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                    .frame(width: 20, height: 28)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The envelopes meet in the middle and swirl, so nobody can follow one from its seat.
private struct Shuffle: View {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGathered = false
    @State private var isFanned = false

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { index in
                let turn = Double(index) / Double(count) * 360
                Packet(width: 56)
                    .rotationEffect(.degrees(isFanned ? 0 : turn))
                    .offset(offset(index))
                    .opacity(reduceMotion && !isFanned ? 0 : 1)
            }
        }
        .rotationEffect(.degrees(isFanned && !reduceMotion ? 360 : 0))
        .thud(.impact(weight: .light), trigger: isFanned)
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
        CardView(card: card, width: width)
            .opacity(isFaceUp ? 1 : 0)
            .rotation3DEffect(.degrees(isFaceUp || reduceMotion ? 0 : 90), axis: (x: 0, y: 1, z: 0))
            .thud(.impact(weight: .medium), trigger: isFaceUp)
            .task {
                try? await Task.sleep(for: .milliseconds(180 * order))
                withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.36)) { isFaceUp = true }
            }
    }
}

/// Two picks, one after the other: funniest by candlelight, then the planted answer in the dark.
struct VoteScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat
    @State private var selected: AnswerID?

    private var isPickingSaboteur: Bool { view.myFunniestVote != nil }
    private var isDone: Bool { view.mySaboteurVote != nil }
    /// Two or three answers have room for bigger words.
    private var isRoomy: Bool { view.answers.count <= 3 }
    private var words: CGFloat { isRoomy ? 21 : 17 }

    var body: some View {
        let isNight = isPickingSaboteur, listTop: CGFloat = isNight ? 203 : 184
        LidTop(top: 108, isNight: isNight)
        VStack(spacing: 3) {
            Lines(
                lines: isNight ? ["Which answer hides", "the planted card?"] : ["Which one’s funniest?"],
                size: isNight ? 26 : 27, lineHeight: 1)
                .accessibilityAddTraits(.isHeader)
            Text(view.prompt.text)
                .font(Fonts.interface(15, weight: 600))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .at(20, isNight ? 127 : 130, width: 350, alignment: .top)
        ScrollView {
            VStack(spacing: isRoomy ? 22 : 6) {
                ForEach(view.answers) { answer in row(answer, isNight: isNight) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 9)
            .frame(minHeight: isRoomy ? stageHeight - 146 - listTop : nil)
        }
        .scrollBounceBehavior(.basedOnSize)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 8)
            }
        }
        .at(0, listTop, width: 390, height: stageHeight - 146 - listTop)
        .thud(.selection, trigger: selected) { _, new in new != nil }
        // Faces of those who have finished: never a count, and never what they picked.
        HStack(spacing: 8) {
            Text("Voted").bodyText(bold: true)
            ForEach(view.seats.filter(\.isReady)) { seat in
                Head(id: seat.id, size: 32).accessibilityHidden(false).accessibilityLabel(seat.player.name)
            }
        }
        .at(20, stageHeight - 139, width: 350, height: 34, alignment: .center)
        Group {
            if let selected, !isDone {
                Button(isNight ? "Accuse number \(selected + 1)" : "Vote for number \(selected + 1)") { confirm() }
                    .buttonStyle(PlateButton())
            } else {
                Text(isDone ? "Waiting for the others" : (isNight ? "Tap an answer to accuse" : "Tap an answer to vote"))
                    .bodyText(bold: true)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Palette.ink.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .at(20, stageHeight - 92, width: 350)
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

    private func row(_ answer: Answer, isNight: Bool) -> some View {
        let isMine = answer.id == view.myAnswer, isSelected = answer.id == selected
        let shape = RoundedRectangle(cornerRadius: isMine ? 8 : 6)
        // The first card of the player's own answer leaves room for “Yours”.
        let blocks = TextFit.slips(
            answer.cards.enumerated().map { ($1.text, isMine ? ($0 == 0 ? 200 : 244) : 262) },
            largest: words, padding: isMine ? 0 : Slip.padding)
        return Button { selected = answer.id } label: {
            HStack(spacing: 5) {
                Text("\(answer.id + 1)")
                    .font(Fonts.display(26))
                    .foregroundStyle(isMine ? Palette.cream : Palette.ink)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: isMine ? 0 : 3) {
                    ForEach(Array(zip(answer.cards, blocks)), id: \.0.id) { card, words in
                        if isMine { plain(card, words) } else { Slip(card: card, words: words) }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 2)
            .padding(.vertical, (isNight ? 3 : 4) + (isRoomy ? 8 : 0))
            .frame(minHeight: 50)
            .background {
                if isMine {
                    shape.fill(Palette.ink.opacity(0.62))
                } else {
                    shape.fill(isNight && !isSelected ? Color(hex: 0xD0CFE2) : Palette.paper)
                    if isSelected { shape.inset(by: -2).stroke(Palette.lip, lineWidth: 4) }
                }
            }
            .background {
                if !isMine {
                    shape.fill(isNight ? Color(hex: 0x8D86A8) : Palette.paperEdge).offset(y: 3)
                }
            }
            .overlay(alignment: isMine && answer.cards.count > 1 ? .topTrailing : .trailing) {
                if isMine {
                    Text("Yours").font(Fonts.display(18)).foregroundStyle(Palette.cream).padding(.top, answer.cards.count > 1 ? 9 : 0).padding(.trailing, 14)
                } else if isSelected {
                    // The glove points in from beyond the edge of the screen.
                    if isNight {
                        Image("part-glove").resizable().frame(width: 97, height: 54).offset(x: 24)
                    } else {
                        Image("part-kiss").resizable().frame(width: 46, height: 37).offset(x: -5)
                    }
                } else {
                    Circle().strokeBorder(Color(hex: 0x7A6455), lineWidth: 2.5).frame(width: 22, height: 22).padding(.trailing, 15)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not `disabled`, which would fade the row.
        .allowsHitTesting(!isMine && !isDone)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A card of the player's own answer, which is out of play.
    private func plain(_ card: Card, _ words: TextFit.Block) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TypeIcon(type: card.type, size: 16, color: card.type.fill).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            Lines(lines: words.lines, size: words.size, lineHeight: 1.12, alignment: .leading)
        }
        .foregroundStyle(Palette.cream)
        .padding(.leading, 6)
        .padding(.vertical, 5)
        .cardAccessibility(card)
    }
}
