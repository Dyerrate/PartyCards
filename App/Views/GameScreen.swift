import GameRules
import SharedPlay
import SwiftUI

struct GameScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let hand: PlayerView?
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isLeaving = false
    /// The round whose points this player has turned to.
    @State private var pointsRound: Int?

    private var isLandscape: Bool {
        table.phase == .build && hand != nil && !isStopped && !isLeaving && verticalSizeClass == .compact
    }

    private var isDeserted: Bool { model.notice == .needPlayers && !model.isWaitingForDealer }

    /// Something is holding the game up, so its own screen is put aside.
    private var isStopped: Bool { model.isWaitingForDealer || model.notice != nil }

    /// The unmask turns over to the points after five seconds, or as soon as the player taps.
    private var showsPoints: Bool {
        table.phase == .unmask && (pointsRound == table.round || (model.secondsLeft ?? .max) <= model.secondsTotal - 5)
    }

    /// The candles go out for anything about the saboteur.
    private var isNight: Bool {
        if isStopped || isLeaving { return false }
        return switch table.phase {
        case .role: hand != nil
        case .unmask: true
        case .vote: hand?.myFunniestVote != nil
        case .prompt, .build, .reveal, .finished: false
        }
    }

    var body: some View {
        Group {
            if isLandscape, let hand {
                Stage(width: 844, height: 390) { height in
                    LandscapeBuildScreen(model: model, view: hand, stageHeight: height)
                    header(width: 205).at(59, 15)
                }
            } else {
                Stage { height in
                    if isLeaving {
                        LeaveScreen(model: model, stageHeight: height) { isLeaving = false }
                    } else {
                        if isStopped {
                            StoppedScreen(model: model, table: table, me: hand?.me, stageHeight: height)
                        } else {
                            phaseContent(height)
                        }
                        if isStopped ? !isDeserted : table.phase != .finished { header(width: 350).at(20, 56) }
                        if let visitor = model.visitor {
                            VisitorCard(visitor: visitor, stageHeight: height) { model.answerVisitor(letIn: $0) }
                        }
                    }
                }
            }
        }
        .background { Room(isNight: isNight, isLandscape: isLandscape) }
        .animation(.easeInOut(duration: 0.4), value: isNight)
        .thud(.impact(weight: .light), trigger: model.secondsLeft) { _, seconds in
            guard hand != nil, !isStopped, table.phase == .build || table.phase == .vote, let seconds else { return false }
            return (1...5).contains(seconds)
        }
        .onChange(of: table.phase == .build && hand != nil && !isLeaving, initial: true) { _, allow in
            AppDelegate.allowLandscape(allow)
        }
        .onDisappear { AppDelegate.allowLandscape(false) }
    }

    @ViewBuilder private func phaseContent(_ height: CGFloat) -> some View {
        let me = hand?.me
        switch table.phase {
        case .reveal: RevealScreen(table: table, me: me, stageHeight: height)
        case .unmask:
            Group {
                if showsPoints {
                    PointsScreen(table: table, hand: hand, stageHeight: height)
                } else {
                    UnmaskScreen(table: table, me: me, stageHeight: height) { pointsRound = table.round }
                }
            }
                .id(table.round)
                // Its layers would fade one by one, with the coffin over the name plate.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
        case .finished: FinalScreen(model: model, table: table, me: me, stageHeight: height)
        case .role, .prompt, .build, .vote:
            if let hand {
                switch table.phase {
                case .role: RoleScreen(model: model, view: hand, stageHeight: height)
                case .prompt: PromptScreen(view: hand, stageHeight: height)
                case .vote: VoteScreen(model: model, view: hand, stageHeight: height)
                default: BuildScreen(model: model, view: hand, stageHeight: height)
                }
            } else {
                WatchingScreen(
                    table: table, place: model.people.first { $0.id == model.playerID }?.place, stageHeight: height)
            }
        }
    }

    private var title: String {
        if isStopped { return !model.isWaitingForDealer && model.notice == .misdeal ? "Dealing again" : "Paused" }
        return switch table.phase {
        case .role: hand == nil ? "Roles" : "Your role"
        case .prompt: table.round == table.rounds ? "Last prompt" : "Prompt"
        case .build: "Build"
        case .reveal: "Reveal"
        case .vote: "Vote"
        case .unmask: showsPoints ? "Points" : "Unmask"
        case .finished: ""
        }
    }

    private func header(width: CGFloat) -> some View {
        let seconds = model.secondsLeft ?? 0
        return CandleHeader(
            title: title, seconds: isStopped ? nil : seconds,
            share: !model.isWaitingForDealer && model.notice != nil ? 1 : CGFloat(seconds) / CGFloat(model.secondsTotal),
            detail: "Round \(table.round) of \(table.rounds)", isNight: isNight, isSnuffed: model.isWaitingForDealer,
            width: width
        ) { isLeaving = true }
    }
}

// MARK: Secrets on a shared screen

private struct CaptureOverrideKey: EnvironmentKey {
    static var defaultValue: Binding<Bool> { .constant(false) }
}

private struct PretendsCaptureKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// For the gallery, because the simulator can't share its screen.
    var pretendsCapture: Bool {
        get { self[PretendsCaptureKey.self] }
        set { self[PretendsCaptureKey.self] = newValue }
    }

    /// True once the player has chosen to show their hand during this screen capture.
    var captureOverride: Binding<Bool> {
        get { self[CaptureOverrideKey.self] }
        set { self[CaptureOverrideKey.self] = newValue }
    }
}

/// Shows secrets, or the cloth over them while the screen is being shared or recorded.
private struct Covered<Secret: View>: View {
    let stageHeight: CGFloat
    var isLandscape = false
    @ViewBuilder let secret: Secret
    @AppStorage(Preferences.coversHandKey) private var coversHand = true
    @Environment(\.isSceneCaptured) private var isCaptured
    @Environment(\.captureOverride) private var captureOverride
    @Environment(\.pretendsCapture) private var pretendsCapture

    private var isCovered: Bool {
        (isCaptured || pretendsCapture) && coversHand && !captureOverride.wrappedValue
    }

    var body: some View {
        if isCovered {
            HandCover(stageHeight: stageHeight, isLandscape: isLandscape) { captureOverride.wrappedValue = true }
        } else {
            secret
        }
    }
}

// MARK: Role

/// The staging and button are the same for both roles. Only the words and the card differ.
struct RoleScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat
    @Environment(\.seatLooks) private var looks

    private var isReady: Bool { view.seats.first { $0.id == view.me }?.isReady ?? false }

    var body: some View {
        Covered(stageHeight: stageHeight) {
            Moonbeam()
            Figure(face: looks.face(of: view.me), width: 300).at(45, 250)
            LinearGradient(
                stops: [.init(color: Palette.night.opacity(0), location: 0.3), .init(color: Palette.night.opacity(0.72), location: 1)],
                startPoint: UnitPoint(x: 0, y: 0.2), endPoint: UnitPoint(x: 1, y: 0.6))
                .at(-60, 240, width: 510, height: stageHeight - 240)
                .allowsHitTesting(false)
            LidTop(top: 566, isNight: true)
            ForEach([-3, 3, -2, 2, -1, 1], id: \.self) { step in
                CardBack(width: 124)
                    .overlay { RoundedRectangle(cornerRadius: 7.7).fill(Palette.nightHi.opacity(0.58)) }
                    .rotationEffect(.degrees(Double(step) * 9))
                    .at(133 + CGFloat(step) * 30, 502 + CGFloat(abs(step)) * 9)
            }
            CardView(card: view.markedCard, width: 166, mark: Mark(card: view.markedCard, in: view)).at(112, 470)
            VStack(spacing: 10) {
                Lines(
                    lines: view.isSaboteur ? ["You’re the saboteur.", "Act normal."] : ["You’re innocent.", "This time."],
                    size: 34)
                    .accessibilityAddTraits(.isHeader)
                Text(view.isSaboteur
                     ? "You have to play this card. Make it sound like your own terrible idea."
                     : "Your tagged card is harmless. Someone else’s is planted. Get the laugh, then catch them.")
                    .bodyText(17)
            }
            .multilineTextAlignment(.center)
            .at(20, 112, width: 350, alignment: .top)
            VStack(spacing: 9) {
                Button(isReady ? "Waiting for the others" : "Got it") { model.ready() }
                    .buttonStyle(PlateButton())
                    .disabled(isReady)
                Text("Only you can see this. Keep a straight face.").bodyText(14)
            }
            .at(20, stageHeight - 114, width: 350, alignment: .top)
        }
    }
}

private struct Moonbeam: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addLines([
                    CGPoint(x: -40, y: 90), CGPoint(x: 70, y: 40), CGPoint(x: 390, y: 520), CGPoint(x: 390, y: 640),
                    CGPoint(x: 40, y: 640),
                ])
            }
            .fill(LinearGradient(
                colors: [Palette.moon.opacity(0.42), Palette.moon.opacity(0.06)], startPoint: .topLeading,
                endPoint: UnitPoint(x: 0.35, y: 1)))
            EllipticalGradient(colors: [Palette.moon.opacity(0.5), Palette.moon.opacity(0)])
                .at(-35, 230, width: 460, height: 380)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Prompt

struct PromptScreen: View {
    let view: PlayerView
    let stageHeight: CGFloat

    private var isLast: Bool { view.round == view.rounds }
    /// A single guest sits at the head, a little larger, so the wreath hangs lower.
    private var down: CGFloat { view.seats.count == 2 ? 12 : 0 }

    var body: some View {
        TableScene(table: view.table, me: view.me, mood: isLast ? .shock : .idle, hasNamePlate: !isLast)
        if isLast {
            PromptPaper(prompt: view.prompt, width: 346, height: 116, largest: 26).at(22, 396 + down)
            // The wreath has a solid middle, so the number goes on top of it.
            Picture("wreath-back", 91, 188 + down, 208, 205)
            Text("x\(view.pointsMultiplier)")
                .font(Fonts.display(68))
                .foregroundStyle(Palette.brassHi)
                .at(94, 188 + 51 + down, width: 204, height: 70, alignment: .center)
            Picture("wreath-front", 91, 188 + down, 208, 205)
            Text("It all counts double")
                .font(Fonts.display(15))
                .foregroundStyle(Palette.ink)
                .at(91, 188 + 167 + down, width: 208, height: 20, alignment: .center)
        } else {
            PromptPaper(prompt: view.prompt, width: 346, height: 150, largest: 32, smallest: 18, hasHeading: true)
                .rotationEffect(.degrees(-1.2))
                .at(22, 302)
        }
        Covered(stageHeight: stageHeight) { HandView(view: view, stageHeight: stageHeight) }
    }
}

// MARK: Build

/// Where the answer lies while it is being put together. The hand shrinks as cards leave it, and
/// the answer takes the room.
@MainActor private struct BuildPlan {
    var spots: [CGRect] = []
    /// Places still waiting for a card.
    var beds: [CGRect] = []
    var buttonTop: CGFloat = 0
    var hintTop: CGFloat = 0

    static let tilts: [Double] = [-0.8, 0.5, 1]

    init(cards: Int, inHand: Int, top: CGFloat, stageHeight: CGFloat) {
        let size = LidCard.size, handTop = HandView.top(inHand, stageHeight: stageHeight), gap: CGFloat = 9
        let foot: CGFloat = 32
        let room = handTop - top - foot - (cards == 0 ? 0 : 64)
        let scale = min(room / size.height, cards == 2 ? 1.27 : 1), w = size.width * scale, h = size.height * scale
        var y = top, drop: CGFloat = 0
        if cards == 3 {
            // The middle one hangs a little lower.
            drop = min(26, max(0, room - h))
            y += max(0, room - h - drop) * 0.42
        }
        let xs = cards == 2 ? [13, 13 + w + gap, 13 + 2 * (w + gap)] : [71 - w / 2, 195 - w / 2, 319 - w / 2]
        let all = xs.enumerated().map { CGRect(x: $1, y: $0 == 1 ? y + drop : y, width: w, height: h) }
        spots = Array(all.prefix(cards))
        beds = Array(all.dropFirst(cards))
        if cards == 2 { beds[0].size.width = 377 - beds[0].minX }
        let end = y + h + drop
        buttonTop = cards < 3 ? end + 10 : (end + 10 + handTop - foot - 54) / 2
        hintTop = cards < 3 ? handTop - 26 : buttonTop + 60
    }
}

struct BuildScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasRequiredCard: Bool { view.requiredCard.map { view.onTable.contains($0) } ?? true }
    private var missing: Person? { model.whoIsMissing(besides: view.me) }

    var body: some View {
        TableScene(table: view.table, me: view.me, showsPackets: true)
        PromptPaper(prompt: view.prompt, width: 210, height: 96).at(90, 201)
        Group {
            if view.isLockedIn {
                Played(view: view, stageHeight: stageHeight)
            } else {
                Covered(stageHeight: stageHeight) { building }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: view.isLockedIn)
        .thud(.impact(weight: .medium), trigger: view.onTable.count) { old, new in new > old }
        .thud(.impact(weight: .heavy), trigger: view.isLockedIn) { _, locked in locked }
    }

    @ViewBuilder private var building: some View {
        let plan = BuildPlan(
            cards: view.onTable.count, inHand: view.hand.count, top: missing == nil ? 310 : 370,
            stageHeight: stageHeight)
        if let missing { MissingNote(person: missing).at(20, 311) }
        ZStack(alignment: .topLeading) {
            ForEach(Array(plan.beds.enumerated()), id: \.offset) { index, bed in
                Image("part-card-bed").resizable()
                    .rotationEffect(.degrees(bed.width < 100 ? 0 : BuildPlan.tilts[view.onTable.count + index]))
                    .at(bed.minX + 1, bed.minY + 1, width: bed.width - 2, height: bed.height - 1)
                    .accessibilityHidden(true)
            }
            ForEach(Array(view.onTable.enumerated()), id: \.element.id) { index, card in
                let spot = plan.spots[index]
                Button { model.takeBack(card) } label: {
                    LidCard(card: card, mark: Mark(card: card, in: view))
                        .scaleEffect(spot.width / LidCard.size.width)
                        .frame(width: spot.width, height: spot.height)
                }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(BuildPlan.tilts[index]))
                .accessibilityHint("Takes this card back")
                .at(spot.minX, spot.minY)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            if view.onTable.isEmpty {
                caption("Pick 1 to 3 cards", plan.hintTop)
            } else {
                // Looks the same for both roles. A saboteur's early tap is ignored without any sign.
                Button("Play face down") {
                    if hasRequiredCard { model.lockIn() }
                }
                .buttonStyle(PlateButton(height: 52))
                .at(45, plan.buttonTop, width: 300)
                // Always there. A line that only came up for a saboteur would give them away.
                caption(hasRequiredCard ? "Tap a card to take it back" : "Your planted card has to go in", plan.hintTop)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.7),
                   value: view.onTable)
        HandView(view: view, stageHeight: stageHeight, canPlay: view.onTable.count < 3) { model.place($0) }
    }

    private func caption(_ text: String, _ y: CGFloat) -> some View {
        Text(text).bodyText(15, bold: true).at(20, y, width: 350, height: 18, alignment: .center)
    }
}

/// The player's own envelope on the lid. It looks the same whatever is in it.
private struct Played: View {
    let view: PlayerView
    let stageHeight: CGFloat

    private var waiting: String {
        let names = view.table.others(than: view.me).filter { !$0.isReady }.map(\.player.name)
        if names.isEmpty { return "Everyone’s done." }
        return "Waiting for " + (names.count > 4 ? "the others" : names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))) + "."
    }

    var body: some View {
        Packet(width: 168).rotationEffect(.degrees(-4)).at(111, 352).transition(.scale)
        VStack(spacing: 8) {
            Text("Your answer’s in").font(Fonts.display(30))
            Text("\(waiting)\nLook natural.").bodyText().multilineTextAlignment(.center)
        }
        .at(30, 512, width: 330, alignment: .top)
        // Seven backs, whatever the player holds.
        ForEach(-3..<4, id: \.self) { step in
            CardBack(width: 118)
                .rotationEffect(.degrees(Double(step) * 8))
                .at(136 + CGFloat(step) * 46, stageHeight - 110 + pow(CGFloat(abs(step)), 1.7) * 7)
        }
    }
}

private struct MissingNote: View {
    let person: Person

    var body: some View {
        HStack(spacing: 10) {
            Head(id: person.id, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(person.name) has passed. Briefly.").display(18, minimum: 13)
                Text("Phone dropped out. Their seat’s saved.").font(Fonts.interface(14, weight: 600))
            }
            .lineLimit(1)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 10)
        .frame(width: 344, height: 40)
        .background(Palette.paper)
        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.ink, lineWidth: 3).padding(-3) }
        .padding(6)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 6))
        .background { RoundedRectangle(cornerRadius: 6).fill(Palette.shadow).offset(y: 6) }
        .accessibilityElement(children: .combine)
    }
}

/// Building an answer with the phone on its side.
struct LandscapeBuildScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat

    private var hasRequiredCard: Bool { view.requiredCard.map { view.onTable.contains($0) } ?? true }

    var body: some View {
        Picture("coffin-lying-day", 33, 82, 780, 282)
        Mourners(table: view.table, me: view.me, showsPackets: true, isLandscape: true)
        PromptPaper(prompt: view.prompt, width: 164, height: 92, largest: 16).at(59, 162)
        if let missing = model.whoIsMissing(besides: view.me) {
            Text("\(missing.name) dropped out. Their seat’s saved.")
                .font(Fonts.interface(14, weight: 800))
                .lineLimit(1)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: 5))
                .at(300, 10, width: 485, alignment: .topTrailing)
        }
        if view.isLockedIn {
            Packet(width: 118).rotationEffect(.degrees(-4)).at(236, 166)
            VStack(alignment: .leading, spacing: 6) {
                Text("Your answer’s in").font(Fonts.display(30))
                Text("Waiting for the others. Look natural.").bodyText()
            }
            .at(378, 170, width: 400)
            ForEach(-3..<4, id: \.self) { step in
                CardBack(width: 118)
                    .rotationEffect(.degrees(Double(step) * 6))
                    .at(363 + CGFloat(step) * 62, 286 + pow(CGFloat(abs(step)), 1.7) * 4)
            }
        } else {
            Covered(stageHeight: stageHeight, isLandscape: true) {
                ForEach(view.onTable.count..<3, id: \.self) { index in
                    Image("part-card-bed").resizable().at(233 + CGFloat(index) * 132, 161, width: 124, height: 92)
                        .accessibilityHidden(true)
                }
                ForEach(Array(view.onTable.enumerated()), id: \.element.id) { index, card in
                    Button { model.takeBack(card) } label: {
                        ShortCard(card: card, width: 124, height: 92, wordsHeight: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Takes this card back")
                    .at(233 + CGFloat(index) * 132, 161)
                }
                Group {
                    if view.onTable.isEmpty {
                        Lines(lines: ["Pick 1 to", "3 cards"], size: 22, lineHeight: 1.1)
                    } else {
                        VStack(spacing: 8) {
                            Button("Play") {
                                if hasRequiredCard { model.lockIn() }
                            }
                            .buttonStyle(PlateButton(height: 50))
                            Text(hasRequiredCard ? "Tap a card to take it back" : "Your planted card has to go in")
                                .font(Fonts.interface(13, weight: 600))
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .at(632, 176, width: 153, alignment: .top)
                HandView(
                    view: view, stageHeight: stageHeight, isLandscape: true, canPlay: view.onTable.count < 3
                ) { model.place($0) }
            }
        }
        Color.clear.frame(width: 0, height: 0)
            .thud(.impact(weight: .medium), trigger: view.onTable.count) { old, new in new > old }
            .thud(.impact(weight: .heavy), trigger: view.isLockedIn) { _, locked in locked }
    }
}
