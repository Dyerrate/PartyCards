import GameRules
import SwiftUI

/// The guide's words, all in one place. If a rule or score changes, change them here too.
private enum Guide {
    static let steps: [(title: String, text: String)] = [
        ("Get everyone in", "You need two to eight people, each with this game on their own iPhone. One taps **Start a game**. The rest tap **Join a game**, or the invite on your FaceTime call."),
        ("Read the prompt", "Each round starts with an unfinished joke. Everyone gets the same one, and everyone tries to finish it."),
        ("Play your answer", "You hold seven cards. Tap one, two or three that finish the joke, then tap **Play face down**."),
        ("One of you is a saboteur", "Each round, one player secretly gets a card tagged **Planted** and has to use it. If your tag says **Harmless**, it isn’t you."),
        ("Vote twice", "The answers appear without names. Vote for the funniest. Then vote for the one you think hides the planted card."),
        ("Most points wins", ""),
    ]

    static var points: [(reason: String, points: Int)] {
        let rules = RuleSet()
        return [
            ("Each vote for your answer as the funniest", rules.pointsPerFunnyVote),
            ("You catch the saboteur", rules.pointsForSpotting),
            ("You’re the saboteur, and fewer than half catch you", rules.pointsForEscaping),
        ]
    }

    static let prompt = Prompt(id: "guide", text: "What the widow whispered at the casket")
    static let finishing = Card(id: "guide-1", type: .action, text: "finishing before")
    static let husband = Card(id: "guide-2", type: .person, text: "the backup husband", art: 0)
    static let buttering = Card(id: "guide-3", type: .action, text: "slowly buttering")
    static let shovel = Card(id: "guide-4", type: .thing, text: "the good shovel", art: 1)
}

struct HowToPlayScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var step: Int

    /// Starts a game from the last page. Nil when there is already one to go back to.
    private let onStart: (() -> Void)?

    init(step: Int = 0, onStart: (() -> Void)? = nil) {
        _step = State(initialValue: step)
        self.onStart = onStart
    }

    private var isLast: Bool { step == Guide.steps.count - 1 }

    var body: some View {
        Stage { height in
            // The words' paper covers the lowest strip of the picture.
            GuidePicture(step: step, height: height)
                .scaleEffect(step == 4 ? 1 : 1.14, anchor: .top)
                .at(0, 98, width: 390, height: height, alignment: .topLeading)
                .accessibilityHidden(true)
            words.at(16, 430, width: 358, height: 264)
            HStack {
                if step > 0 { WordButton("Back") { turn(to: step - 1) } }
                Spacer()
                WordButton("Close") { dismiss() }
            }
            .at(20, 50, width: 350)
            HStack(spacing: 9) {
                ForEach(Guide.steps.indices, id: \.self) { Wick(isLit: $0 <= step) }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step + 1) of \(Guide.steps.count)")
            .at(100, 54, width: 190, alignment: .top)
            Button(!isLast ? "Next" : (onStart == nil ? "Close" : "Start a game")) {
                if !isLast { turn(to: step + 1) } else if let onStart { onStart() } else { dismiss() }
            }
            .buttonStyle(PlateButton(height: 60))
            .at(20, height - 122, width: 350)
        }
        .background { Room(isNight: step == 3) }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { swipe in
            guard abs(swipe.translation.width) > abs(swipe.translation.height) else { return }
            turn(to: step + (swipe.translation.width < 0 ? 1 : -1))
        })
    }

    private func turn(to next: Int) {
        guard Guide.steps.indices.contains(next) else { return }
        withAnimation(.easeInOut(duration: 0.25)) { step = next }
    }

    private var words: some View {
        let page = Guide.steps[step]
        return Paper(line: 3) {
            VStack(spacing: isLast ? 8 : 11) {
                Text(page.title).display(isLast ? 31 : 34, minimum: 24).lineLimit(1).accessibilityAddTraits(.isHeader)
                if isLast { points } else { EvenLines { MarkedText(page.text, size: 19).lineSpacing(3) } }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
        }
    }

    private var points: some View {
        VStack(spacing: 0) {
            ForEach(Guide.points, id: \.reason) { line in
                Rectangle().fill(Palette.paperLine).frame(height: 2)
                HStack {
                    Text(line.reason)
                        .font(Fonts.interface(16, weight: 600))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 235, alignment: .leading)
                    Spacer(minLength: 0)
                    Text("\(line.points)").font(Fonts.display(24))
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
            Rectangle().fill(Palette.paperLine).frame(height: 2)
            Text("Six rounds. The last one counts double.").font(Fonts.interface(16, weight: 800)).padding(.top, 9)
        }
        .padding(.horizontal, 8)
    }
}

/// Candles, lit as far as you have read.
private struct Wick: View {
    let isLit: Bool

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 18, y: size.height / 32)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path { Path(CGRect(x: x, y: y, width: w, height: h)) }
            if isLit {
                func flame(_ top: CGFloat, _ side: CGFloat) -> Path {
                    Path { path in
                        path.move(to: CGPoint(x: 9, y: top))
                        path.addCurve(to: CGPoint(x: 9, y: 14), control1: CGPoint(x: 9 + side, y: top + 6), control2: CGPoint(x: 8 + side, y: 13))
                        path.addCurve(to: CGPoint(x: 9, y: top), control1: CGPoint(x: 10 - side, y: 13), control2: CGPoint(x: 10 - side, y: top + 6))
                    }
                }
                context.fill(flame(1, 6), with: .color(Palette.flame))
                context.fill(flame(6, 3), with: .color(Palette.brassHi))
            }
            context.fill(box(4, 16, 10, 14), with: .color(isLit ? Palette.cream : Color(hex: 0xB8BCA3)))
            context.fill(box(11, 16, 3, 14), with: .color(isLit ? Color(hex: 0xDDBB84) : Color(hex: 0x899A86)))
            context.fill(box(1, 28, 16, 4), with: .color(isLit ? Palette.brass : Palette.brassLo))
        }
        .frame(width: 21, height: 37)
    }
}

/// Small scenes made from the game's own pieces, 390 wide.
private struct GuidePicture: View {
    let step: Int
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch step {
            case 0:
                Chair(size: 104).at(0, 66)
                Chair(size: 104).at(286, 66)
                figure(.goose, .smug, 150, 134, 190)
                figure(.toad, .smug, 150, 256, 190, isFlipped: true)
                LidTop(top: 176)
                Button("Join a game") {}.buttonStyle(PlateButton(height: 50, padding: 14, hasScrews: false)).allowsHitTesting(false).at(118, 196, width: 154)
            case 1:
                figure(.possum, .laugh, 144, 76, 200)
                figure(.pig, .laugh, 144, 314, 200, isFlipped: true)
                figure(.owl, .shock, 146, 195, 166)
                LidTop(top: 178)
                PromptPaper(prompt: Guide.prompt, width: 236, height: 104, largest: 20, hasHeading: true).at(77, 150)
            case 2:
                LidTop(top: 110)
                PromptPaper(prompt: Guide.prompt, width: 196, height: 78, largest: 17).rotationEffect(.degrees(-1.5)).at(97, 8)
                CardView(card: Guide.finishing, width: 112).rotationEffect(.degrees(-4)).at(70, 118)
                CardView(card: Guide.husband, width: 112).rotationEffect(.degrees(4)).at(208, 118)
            case 3:
                figure(.goose, .smug, 226, 132, 268)
                LidTop(top: 250, isNight: true)
                CardView(card: Guide.shovel, width: 130, mark: .planted).rotationEffect(.degrees(6)).at(222, 86)
            case 4:
                LidTop(top: 14)
                answer(4, [Guide.finishing, Guide.husband], "Funniest", isBrass: true).at(24, 44)
                answer(3, [Guide.buttering, Guide.shovel], "Planted", isBrass: false).at(24, 174)
            default:
                figure(.raccoon, .laugh, 150, 88, 196)
                figure(.mole, .laugh, 150, 302, 196, isFlipped: true)
                figure(.pig, .laugh, 176, 195, 206)
                LidTop(top: 190)
            }
        }
        .frame(width: 390, height: height, alignment: .topLeading)
    }

    private func figure(
        _ face: Face, _ mood: Face.Mood, _ size: CGFloat, _ x: CGFloat, _ base: CGFloat, isFlipped: Bool = false
    ) -> some View {
        Figure(face: face, mood: mood, width: size, isFlipped: isFlipped).at(x - size / 2, base - size * 1.1)
    }

    private func answer(_ number: Int, _ cards: [Card], _ tag: String, isBrass: Bool) -> some View {
        Paper(margin: 4, line: 2, drop: 7) {
            HStack(spacing: 16) {
                Text("\(number)").font(Fonts.display(36))
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(cards) { Slip(card: $0, largest: 18) }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .frame(height: 94)
        }
        .frame(width: 342)
        .overlay(alignment: .topTrailing) {
            Text(tag)
                .font(Fonts.display(18))
                .foregroundStyle(isBrass ? Palette.ink : Palette.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(isBrass ? Palette.brass : Palette.velvet, in: RoundedRectangle(cornerRadius: 6))
                .background { RoundedRectangle(cornerRadius: 6).fill(isBrass ? Palette.brassLo : Palette.velvetLo).offset(y: 3) }
                .rotationEffect(.degrees(4))
                .offset(x: 8, y: -13)
        }
    }
}
