import GameRules
import SwiftUI

/// The guide's words, all in one place. If a rule or score changes, change them here too.
private enum Guide {
    static let steps: [(title: String, text: String)] = [
        ("Read the prompt", "Everyone answers the same one, using cards from their own hand."),
        ("Make it filthy", "Put down one to three cards that finish the joke. Nobody sees whose is whose."),
        ("Someone’s a saboteur", "One secret player has to sneak in a planted card. It might be you. Act normal."),
        ("Vote twice", "Pick the funniest answer. Then pick the one you think hides the planted card."),
    ]

    static var points: [(reason: String, points: Int)] {
        let rules = RuleSet()
        return [
            ("Someone votes you funniest", rules.pointsPerFunnyVote),
            ("You catch the saboteur", rules.pointsForSpotting),
            ("You’re the saboteur and get away", rules.pointsForEscaping),
        ]
    }

    static let prompt = Prompt(id: "guide", text: "What the widow whispered at the casket")
    static let finishing = Card(id: "guide-1", type: .action, text: "finishing before")
    static let husband = Card(id: "guide-2", type: .person, text: "the backup husband")
    static let buttering = Card(id: "guide-3", type: .action, text: "slowly buttering")
    static let shovel = Card(id: "guide-4", type: .thing, text: "the good shovel")
}

struct HowToPlayScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0

    private var isLast: Bool { step == Guide.steps.count - 1 }

    var body: some View {
        Stage(width: 390, height: 788) { height in
            HStack {
                if step > 0 {
                    Button { withAnimation { step -= 1 } } label: { barLabel("Back", alignment: .leading) }
                }
                Spacer()
                Button { dismiss() } label: { barLabel("Close", alignment: .trailing) }
            }
            .at(20, 0, width: 350)
            TabView(selection: $step) {
                ForEach(Guide.steps.indices, id: \.self) { page($0).tag($0) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .at(0, 60, width: 390, height: height - 210)
            dots.at(20, height - 136, width: 350, alignment: .center)
            Button(isLast ? "Let’s play" : "Next") {
                if isLast { dismiss() } else { withAnimation { step += 1 } }
            }
            .buttonStyle(ChunkyButton())
            .at(20, height - 110, width: 350)
        }
        .foregroundStyle(Palette.cream)
        .background(Palette.room.ignoresSafeArea())
    }

    private func barLabel(_ text: String, alignment: Alignment) -> some View {
        Text(text).bodyText(bold: true).frame(minWidth: 60, minHeight: 44, alignment: alignment)
    }

    private func page(_ index: Int) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                GuidePicture(step: index)
                    .frame(width: 330, height: 230)
                    .padding(.top, 18)
                    .padding(.bottom, 14)
                    .accessibilityHidden(true)
                Text(Guide.steps[index].title).display(40, minimum: 28).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text(Guide.steps[index].text).bodyText(19)
                if index == Guide.steps.count - 1 { points }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 30)
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Points").display(22)
            ForEach(Guide.points, id: \.reason) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(line.reason).bodyText().multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text("\(line.points)").display(22).foregroundStyle(Palette.points)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Palette.roomDeep, in: Corners.button)
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(Guide.steps.indices, id: \.self) { index in
                Capsule()
                    .fill(index == step ? Palette.pink : Color(hex: 0x7FB3A6))
                    .frame(width: index == step ? 26 : 10, height: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step + 1) of \(Guide.steps.count)")
    }
}

/// Small scenes, 330 by 230, made from the game's own pieces.
private struct GuidePicture: View {
    let step: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch step {
            case 0: prompt
            case 1: cards
            case 2: saboteur
            default: votes
            }
        }
        .frame(width: 330, height: 230, alignment: .topLeading)
    }

    private func table(_ y: CGFloat, _ width: CGFloat, _ height: CGFloat, wood: WoodColors = .day) -> some View {
        TableTop(
            shape: TableShape(center: CGPoint(x: 165, y: y), radius: CGSize(width: width, height: height)),
            wood: wood)
    }

    @ViewBuilder private var prompt: some View {
        FaceView(face: .possum, size: 84).at(24, 18)
        FaceView(face: .badger, size: 92).at(119, 2)
        FaceView(face: .pig, size: 84, isFlipped: true).at(222, 18)
        table(160, 156, 54)
        PromptSheet(prompt: Guide.prompt, size: 25, tilt: -2).at(62, 96, width: 206)
    }

    @ViewBuilder private var cards: some View {
        table(150, 160, 62)
        card(Guide.finishing, width: 128, height: 166).rotationEffect(.degrees(-6)).at(34, 26)
        card(Guide.husband, width: 128, height: 166).rotationEffect(.degrees(5)).at(168, 34)
    }

    @ViewBuilder private var saboteur: some View {
        ZStack(alignment: .topLeading) {
            Palette.night
            Spotlight(from: 120...180, to: 40...270, height: 230)
            FaceView(face: .goose, size: 156).at(34, 24)
            table(214, 220, 30, wood: .night)
        }
        .frame(width: 330, height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        card(Guide.shovel, width: 112, height: 140, mark: .planted).rotationEffect(.degrees(6)).at(196, 66)
    }

    @ViewBuilder private var votes: some View {
        answer(4, [Guide.finishing, Guide.husband]).at(6, 34)
        tag("Funniest").at(22, 2)
        answer(3, [Guide.buttering, Guide.shovel]).at(6, 150)
        tag("Planted").at(22, 118)
    }

    private func card(_ card: Card, width: CGFloat, height: CGFloat, mark: Mark = .none) -> some View {
        CardTile(card: card, textSize: 23, minimumSize: 18, lines: 4, iconSize: 20, shape: Corners.card, mark: mark)
            .frame(width: width, height: height)
    }

    private func answer(_ number: Int, _ cards: [Card]) -> some View {
        HStack(spacing: 4) {
            Text("\(number)").display(22).foregroundStyle(Palette.ink).padding(.trailing, 4)
            ForEach(cards) { CardChip(card: $0, size: 15) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: 318, height: 58)
        .background(Palette.cream, in: Corners.row)
        .overlay { Corners.row.stroke(Palette.pink, lineWidth: 5) }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .display(17)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(Palette.pink, in: Corners.chip)
    }
}
