import GameRules
import SwiftUI

struct GameScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let hand: PlayerView?
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var confirmsLeaving = false

    private var isLandscape: Bool { table.phase == .build && hand != nil && !isStopped && verticalSizeClass == .compact }

    /// Something is holding the game up, so its own screen is put aside.
    private var isStopped: Bool { model.isWaitingForDealer || model.notice != nil }

    /// The room goes dark for anything about the saboteur.
    private var isNight: Bool {
        if isStopped { return false }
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
                Stage(width: 844, height: 390) { _ in
                    BuildScreen(model: model, view: hand, isLandscape: true, stageHeight: 390)
                    timer.at(59, 10, width: 250)
                }
                .ignoresSafeArea()
            } else {
                // The artboards' 844 less the 56 above the timer.
                Stage(width: 390, height: 788) { height in
                    if isStopped {
                        StoppedScreen(model: model, table: table, me: hand?.me, stageHeight: height)
                    } else {
                        phaseContent(height)
                    }
                    if table.phase != .finished { timer.at(20, 0, width: 350) }
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .foregroundStyle(Palette.cream)
        .background((isNight ? Palette.night : Palette.room).ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: model.secondsLeft) { _, seconds in
            guard hand != nil, !isStopped, table.phase == .build || table.phase == .vote, let seconds else { return false }
            return (1...5).contains(seconds)
        }
        .confirmationDialog("Leave this game?", isPresented: $confirmsLeaving, titleVisibility: .visible) {
            Button("Leave game", role: .destructive) { model.quit() }
        }
        .onChange(of: table.phase, initial: true) { _, phase in
            AppDelegate.allowLandscape(phase == .build && hand != nil)
        }
        .onDisappear { AppDelegate.allowLandscape(false) }
    }

    @ViewBuilder private func phaseContent(_ height: CGFloat) -> some View {
        let me = hand?.me
        switch table.phase {
        case .reveal: RevealScreen(table: table, me: me, stageHeight: height)
        case .unmask: UnmaskScreen(model: model, table: table, me: me, stageHeight: height)
        case .finished: FinalScreen(model: model, table: table, me: me, stageHeight: height)
        case .role, .prompt, .build, .vote:
            if let hand {
                switch table.phase {
                case .role: RoleScreen(model: model, view: hand, stageHeight: height)
                case .prompt: PromptScreen(view: hand, stageHeight: height)
                case .vote: VoteScreen(model: model, view: hand, stageHeight: height)
                default: BuildScreen(model: model, view: hand, isLandscape: false, stageHeight: height)
                }
            } else {
                WatchingScreen(
                    table: table, place: model.people.first { $0.id == model.playerID }?.place, stageHeight: height)
            }
        }
    }

    private var phaseName: String {
        if isStopped { return model.notice == .misdeal ? "Dealing" : "Paused" }
        return switch table.phase {
        case .role: hand == nil ? "Roles" : "Your role"
        case .prompt: "Prompt"
        case .build: "Build"
        case .reveal: "Reveal"
        case .vote: "Vote"
        case .unmask: "Unmask"
        case .finished: ""
        }
    }

    private var timer: some View {
        let seconds = model.secondsLeft ?? 0
        return VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(isStopped ? phaseName : "\(phaseName), \(seconds)s").display(20)
                Spacer()
                Menu {
                    Button("Leave game", role: .destructive) { confirmsLeaving = true }
                } label: {
                    Text("Round \(table.round) of \(table.rounds)" + (table.pointsMultiplier > 1 ? ", double" : ""))
                        .bodyText(bold: true)
                        .foregroundStyle(Palette.cream)
                }
            }
            Fuse(share: min(1, CGFloat(seconds) / CGFloat(model.secondsTotal)))
        }
    }
}

/// A burning fuse that shortens from the right.
private struct Fuse: View {
    let share: CGFloat

    var body: some View {
        GeometryReader { space in
            let end = max(2, space.size.width * share)
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.3)).frame(height: 5)
                Line()
                    .stroke(Color(hex: 0xE7C48A), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [7, 6]))
                    .frame(width: end)
                Circle()
                    .fill(Color(hex: 0xFF8A2B))
                    .overlay { Circle().fill(Color(hex: 0xFFE27A)).padding(3.5) }
                    .frame(width: 14, height: 14)
                    .offset(x: end - 7)
            }
            .frame(maxHeight: .infinity)
            .animation(.linear(duration: 1), value: share)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

/// The staging and button are the same for both roles. Only the words and the card differ.
struct RoleScreen: View {
    let model: GameModel
    let view: PlayerView
    let stageHeight: CGFloat

    private var isReady: Bool { view.seats.first { $0.id == view.me }?.isReady ?? false }

    var body: some View {
        Spotlight(from: 150...240, to: 20...370, height: 584)
        VStack(spacing: 10) {
            Text(view.isSaboteur ? "You’re the saboteur.\nAct normal." : "You’re innocent.\nThis time.")
                .display(37, minimum: 28)
                .accessibilityAddTraits(.isHeader)
            Text(view.isSaboteur
                 ? "You have to play this card. Make it sound like your own terrible idea."
                 : "One of them is sneaking in a planted card. Make people laugh, then catch them.")
                .bodyText(17)
        }
        .multilineTextAlignment(.center)
        .at(24, 50, width: 342, alignment: .top)
        PlayerFace(id: view.me, size: 210).at(90, 234)
        TableTop(
            shape: TableShape(center: CGPoint(x: 195, y: 584), radius: CGSize(width: 270, height: 150)),
            wood: .night)
        CardTile(
            card: view.markedCard, textSize: 23, minimumSize: 18, lines: 4, iconSize: 18,
            shape: Corners.card, mark: Mark(card: view.markedCard, in: view))
            .at(125, 464, width: 140, height: 172)
        VStack(spacing: 10) {
            Button(isReady ? "Waiting for the others" : "Got it") { model.ready() }
                .buttonStyle(ChunkyButton())
                .disabled(isReady)
            Text("Only you can see this. Everyone’s looks the same.").bodyText(14)
        }
        .at(20, stageHeight - 120, width: 350, alignment: .top)
    }
}

/// A beam of light from above.
struct Spotlight: View {
    let from: ClosedRange<CGFloat>
    let to: ClosedRange<CGFloat>
    let height: CGFloat

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: from.lowerBound, y: -120))
            path.addLine(to: CGPoint(x: from.upperBound, y: -120))
            path.addLine(to: CGPoint(x: to.upperBound, y: height))
            path.addLine(to: CGPoint(x: to.lowerBound, y: height))
        }
        .fill(Palette.spotlight.opacity(0.55))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PromptScreen: View {
    let view: PlayerView
    let stageHeight: CGFloat

    var body: some View {
        TableScene(table: view.table, me: view.me)
        PromptSheet(prompt: view.prompt, size: 36, minimum: 28, tilt: -2)
            .at(78, 166, width: 234, alignment: .top)
        CoverableHand(view: view, isLandscape: false, stageHeight: stageHeight)
    }
}

/// The hand, or the cloth over it while the screen is being captured.
private struct CoverableHand: View {
    let view: PlayerView
    let isLandscape: Bool
    let stageHeight: CGFloat
    var canPlay = false
    var tableEdge: CGFloat = 0
    var onPlay: (Card) -> Void = { _ in }
    @Environment(\.isSceneCaptured) private var isCaptured
    @Environment(\.captureOverride) private var captureOverride

    var body: some View {
        if isCaptured, !captureOverride.wrappedValue {
            HandCover { captureOverride.wrappedValue = true }
                .at(0, stageHeight - (isLandscape ? 180 : 350), width: isLandscape ? 844 : 390,
                    height: isLandscape ? 180 : 350)
        } else {
            HandView(view: view, isLandscape: isLandscape, canPlay: canPlay, tableEdge: tableEdge, onPlay: onPlay)
                .at(isLandscape ? 59 : 8, isLandscape ? stageHeight - 171 : stageHeight - HandView.stackHeight,
                    width: isLandscape ? 726 : 374, height: isLandscape ? 150 : HandView.stackHeight - 14,
                    alignment: isLandscape ? .topLeading : .bottom)
        }
    }
}

private struct CaptureOverrideKey: EnvironmentKey {
    static var defaultValue: Binding<Bool> { .constant(false) }
}

extension EnvironmentValues {
    /// True once the player has chosen to show their hand during this screen capture.
    var captureOverride: Binding<Bool> {
        get { self[CaptureOverrideKey.self] }
        set { self[CaptureOverrideKey.self] = newValue }
    }
}

struct BuildScreen: View {
    let model: GameModel
    let view: PlayerView
    let isLandscape: Bool
    let stageHeight: CGFloat
    @Environment(\.isSceneCaptured) private var isCaptured
    @Environment(\.captureOverride) private var captureOverride

    private var isCovered: Bool { isCaptured && !captureOverride.wrappedValue }
    private var hasRequiredCard: Bool { view.requiredCard.map { view.onTable.contains($0) } ?? true }

    var body: some View {
        Group {
            TableScene(table: view.table, me: view.me, shape: isLandscape ? .landscape : .play)
            if isLandscape {
                PromptSheet(prompt: view.prompt, size: 20, minimum: 14).at(62, 122, width: 184, height: 92, alignment: .top)
                spots.at(260, 122, width: 314)
                playButton.at(592, 126, width: 160, alignment: .top)
            } else {
                PromptSheet(prompt: view.prompt, minimum: 16).at(112, 138, width: 166, height: 146, alignment: .top)
                spots.at(20, 288, width: 350)
                playButton.at(20, 386, width: 350, alignment: .top)
            }
            CoverableHand(
                view: view, isLandscape: isLandscape, stageHeight: stageHeight,
                canPlay: !view.isLockedIn && view.onTable.count < 3,
                tableEdge: isLandscape ? 214 : 380, onPlay: { model.place($0) })
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: view.onTable.count) { old, new in new > old }
        .sensoryFeedback(.impact(weight: .heavy), trigger: view.isLockedIn) { _, locked in locked }
    }

    /// Three places on the table for the player's own answer.
    private var spots: some View {
        HStack(spacing: 8) {
            if view.isLockedIn {
                // One packet, whatever is in it.
                Packet(width: 62).frame(maxWidth: .infinity).transition(.scale)
            } else {
                ForEach(isCovered ? [] : view.onTable) { card in
                    Button { model.takeBack(card) } label: { CardTile(card: card).frame(height: 88) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Takes this card back")
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                ForEach(isCovered ? 0..<3 : view.onTable.count..<3, id: \.self) { _ in
                    Corners.tableCard
                        .fill(Color(hex: 0x3C1908).opacity(0.35))
                        .overlay {
                            Corners.tableCard.strokeBorder(
                                Palette.cream.opacity(0.75), style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                        }
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 88)
        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: view.onTable)
        .animation(.easeInOut(duration: 0.3), value: view.isLockedIn)
    }

    /// Looks the same for both roles. A saboteur's early tap is ignored without any sign.
    @ViewBuilder private var playButton: some View {
        VStack(spacing: 5) {
            if view.isLockedIn {
                outlined("Waiting for the others")
            } else if view.onTable.isEmpty {
                outlined("Pick 1 to 3 cards")
            } else if !isCovered {
                Button(isLandscape ? "Play" : "Play face down") {
                    if hasRequiredCard { model.lockIn() }
                }
                .buttonStyle(ChunkyButton(height: 48))
                Text(hasRequiredCard ? "Tap a card to take it back" : "Your planted card has to go in")
                    .bodyText(14, bold: true)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func outlined(_ label: String) -> some View {
        Text(label)
            .bodyText(bold: true)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .overlay { Corners.button.strokeBorder(Palette.cream, lineWidth: 3) }
    }
}
