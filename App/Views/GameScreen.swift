import GameRules
import SwiftUI

struct GameScreen: View {
    let model: GameModel
    let view: PlayerView
    @State private var confirmsLeaving = false

    /// Pink is public, black is secret.
    private var isSecret: Bool {
        switch view.phase {
        case .role, .unmask: true
        case .vote: view.myFunniestVote != nil
        case .prompt, .build, .reveal, .finished: false
        }
    }

    private var ground: Color { isSecret ? Palette.ink : Palette.table }
    private var text: Color { isSecret ? Palette.paper : Palette.ink }

    var body: some View {
        VStack(spacing: 0) {
            if view.phase != .finished { header }
            phaseContent.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(text)
        .background(ground.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: model.secondsLeft) { _, seconds in
            guard view.phase == .build || view.phase == .vote, let seconds else { return false }
            return (1...5).contains(seconds)
        }
        .confirmationDialog("Leave this game?", isPresented: $confirmsLeaving, titleVisibility: .visible) {
            Button("Leave game", role: .destructive) { model.quit() }
        }
        .onChange(of: view.phase, initial: true) { _, phase in
            AppDelegate.allowLandscape(phase == .build)
        }
        .onDisappear { AppDelegate.allowLandscape(false) }
    }

    private var phaseName: String {
        switch view.phase {
        case .role: "Your role"
        case .prompt: "Prompt"
        case .build: "Build"
        case .reveal: "Reveal"
        case .vote: "Vote"
        case .unmask: "Unmask"
        case .finished: ""
        }
    }

    private var header: some View {
        let seconds = model.secondsLeft ?? 0
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Menu {
                    Button("Leave game", role: .destructive) { confirmsLeaving = true }
                } label: {
                    Text("Round \(view.round) of \(view.rounds)" + (view.pointsMultiplier > 1 ? ", double points" : ""))
                        .bodyText(weight: 600)
                        .foregroundStyle(text)
                }
                Spacer()
                Text("\(phaseName), \(seconds)s").display(23)
            }
            GeometryReader { space in
                Rectangle()
                    .fill(text)
                    .frame(width: space.size.width * min(1, CGFloat(seconds) / CGFloat(model.secondsTotal)))
                    .animation(.linear(duration: 0.3), value: seconds)
            }
            .frame(height: 10)
            .overlay { Rectangle().strokeBorder(text, lineWidth: 2) }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 8)
    }

    @ViewBuilder private var phaseContent: some View {
        switch view.phase {
        case .role: RoleScreen(model: model, view: view)
        case .prompt: PromptScreen(view: view)
        case .build: BuildScreen(model: model, view: view)
        case .reveal: RevealScreen(view: view)
        case .vote: VoteScreen(model: model, view: view)
        case .unmask: UnmaskScreen(model: model, view: view)
        case .finished: FinalScreen(model: model, view: view)
        }
    }
}

/// The layout, ground and button are the same for both roles. Only the words differ.
struct RoleScreen: View {
    let model: GameModel
    let view: PlayerView

    private var isReady: Bool { view.seats.first { $0.id == view.me }?.isReady ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(view.isSaboteur ? "You’re the saboteur. Act normal." : "You’re innocent. This time.")
                .display(64, minimum: 40, weight: 900)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 32)
            Text(view.isSaboteur
                 ? "You must play this card. Make it sound like your own idea."
                 : "One player is sneaking in a planted card. Make people laugh, then catch them.")
                .bodyText(19)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
            CardTile(card: view.markedCard, textSize: 30, minimumSize: 20, lines: 4, radius: 10,
                     mark: Mark(card: view.markedCard, in: view))
                .frame(width: 150, height: 196)
                .padding(.top, 32)
            Spacer(minLength: 12)
            Button(isReady ? "Waiting for the others" : "Got it") { model.ready() }
                .buttonStyle(BarButton(fill: Palette.paper, text: Palette.ink))
                .disabled(isReady)
            Text("Everyone sees a screen like this. Keep a straight face.")
                .bodyText(15)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
    }
}

struct PromptScreen: View {
    let view: PlayerView

    var body: some View {
        VStack(spacing: 0) {
            PromptSheet(prompt: view.prompt, size: 50, minimum: 34)
                .rotationEffect(.degrees(-1.5))
                .padding(.horizontal, Metrics.margin)
                .padding(.top, 26)
            Spacer(minLength: 12)
            HandView(view: view)
                .padding(.horizontal, Metrics.handMargin)
        }
    }
}

struct BuildScreen: View {
    let model: GameModel
    let view: PlayerView
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var trayBottom: CGFloat = 0

    private var isLandscape: Bool { verticalSizeClass == .compact }
    private var hasRequiredCard: Bool { view.requiredCard.map(view.onTable.contains) ?? true }

    var body: some View {
        Group {
            if isLandscape { landscape } else { portrait }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: view.onTable.count) { old, new in new > old }
        .sensoryFeedback(.impact(weight: .heavy), trigger: view.isLockedIn) { _, locked in locked }
    }

    private var portrait: some View {
        GeometryReader { space in
            // Small iPhones need tighter strips to fit the tray and all seven cards.
            let isShort = space.size.height < 680
            VStack(spacing: 0) {
                Group {
                    PromptSheet(prompt: view.prompt).padding(.top, 14)
                    tray.padding(.top, 14)
                    playButton.padding(.top, 14)
                }
                .padding(.horizontal, Metrics.margin)
                Spacer(minLength: 8)
                hand(stripVisible: isShort ? 38 : Metrics.stripVisible)
                    .padding(.horizontal, Metrics.handMargin)
            }
        }
    }

    private var landscape: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                PromptSheet(prompt: view.prompt, size: 27, minimum: 20)
                tray
                playButton.frame(width: 150)
            }
            Spacer(minLength: 0)
            hand(stripVisible: Metrics.stripVisible)
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, 12)
    }

    private func hand(stripVisible: CGFloat) -> some View {
        HandView(
            view: view, isLandscape: isLandscape, stripVisible: stripVisible,
            canPlay: !view.isLockedIn && view.onTable.count < 3,
            trayBottom: trayBottom, onPlay: { model.place($0) })
    }

    private var tray: some View {
        HStack(spacing: 8) {
            if view.onTable.isEmpty {
                Text("Tap a card, or flick it up here")
                    .bodyText(weight: 600)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            ForEach(view.onTable) { card in
                if view.isLockedIn {
                    CardBack().frame(maxWidth: 170)
                } else {
                    Button { model.takeBack(card) } label: { CardTile(card: card) }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 170)
                        .accessibilityHint("Takes this card back")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Metrics.trayHeight)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { trayBottom = $0 }
    }

    /// Looks the same for both roles. A saboteur's early tap is ignored without any sign.
    @ViewBuilder private var playButton: some View {
        VStack(spacing: 6) {
            if view.isLockedIn {
                outlined("Waiting for the others")
            } else if view.onTable.isEmpty {
                outlined("Pick 1 to 3 cards")
            } else {
                Button(isLandscape ? "Play" : "Play face down") {
                    if hasRequiredCard { model.lockIn() }
                }
                .buttonStyle(BarButton())
            }
            // Always takes up its space, so nothing moves when it appears.
            Text(hasRequiredCard ? "Tap a card to take it back" : "Your planted card has to go in")
                .bodyText(15, weight: 600)
                .multilineTextAlignment(.center)
                .opacity(view.isLockedIn || view.onTable.isEmpty ? 0 : 1)
                .accessibilityHidden(view.isLockedIn || view.onTable.isEmpty)
        }
    }

    private func outlined(_ label: String) -> some View {
        Text(label)
            .bodyText(weight: 700)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: Metrics.buttonHeight)
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.ink, lineWidth: 2) }
    }
}
