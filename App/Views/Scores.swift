import GameRules
import SwiftUI

extension PlayerView {
    func name(_ id: PlayerID) -> String {
        seats.first { $0.id == id }?.player.name ?? id
    }

    var standings: [Seat] { seats.sorted { $0.score > $1.score } }
}

struct UnmaskScreen: View {
    let model: GameModel
    let view: PlayerView
    @State private var hasScored = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let result = view.result {
                Text("The saboteur was").bodyText(19, weight: 600).padding(.top, 22)
                UnmaskedName(name: view.name(result.saboteur))
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        answer(result)
                        Text(verdict(result))
                            .bodyText(19, weight: 600)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 0) {
                            ForEach(view.standings) { seat in row(seat, result) }
                        }
                    }
                    .padding(.vertical, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Button(view.round == view.rounds ? "Final scores" : "Next round") { model.skipWait() }
                .buttonStyle(BarButton(fill: Palette.paper, text: Palette.ink))
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
        .sensoryFeedback(.success, trigger: hasScored)
        .task {
            // After the name has been unmasked.
            try? await Task.sleep(for: .seconds(2))
            hasScored = (view.result?.points[view.me]?.total ?? 0) > 0
        }
    }

    @ViewBuilder private func answer(_ result: RoundResult) -> some View {
        if let answer = view.answers.first(where: { result.authors[$0.id] == result.saboteur }) {
            HStack(spacing: 8) {
                ForEach(answer.cards) { card in
                    CardTile(card: card, textSize: 25, minimumSize: 17, radius: 10,
                             mark: card == result.plantedCard ? .planted : .none)
                }
            }
            .frame(height: 116)
        }
    }

    private func verdict(_ result: RoundResult) -> String {
        let caught = result.spottedBy.count, others = view.seats.count - 1
        let isMe = result.saboteur == view.me
        guard result.saboteurEscaped else { return "\(caught) of \(others) caught it. No escape this time." }
        let count = caught == 0 ? "Nobody caught it." : "Only \(caught) of \(others) caught it."
        let points = result.points[result.saboteur]?.escaping ?? 0
        return count + (isMe ? " You escape with \(points)." : " \(view.name(result.saboteur)) escapes with \(points).")
    }

    private func row(_ seat: PlayerView.Seat, _ result: RoundResult) -> some View {
        let points = result.points[seat.id] ?? PointsEarned()
        return HStack(spacing: 8) {
            Text(seat.player.name).display(23)
            Text(reasons(seat.id, result)).bodyText(14).minimumScaleFactor(0.8).lineLimit(2)
            Spacer(minLength: 0)
            Text(points.total > 0 ? "+\(points.total)" : "0").bodyText(weight: 600).monospacedDigit()
            Text("\(seat.score)").display(23).frame(minWidth: 52, alignment: .trailing)
        }
        .frame(minHeight: 46)
        .overlay(alignment: .top) { Rectangle().fill(Palette.paper.opacity(0.28)).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func reasons(_ id: PlayerID, _ result: RoundResult) -> String {
        let laughs = result.authors.first { $0.value == id }.flatMap { result.funnyVotes[$0.key] } ?? 0
        var parts: [String] = []
        if laughs > 0 { parts.append(laughs == 1 ? "1 laugh" : "\(laughs) laughs") }
        if result.spottedBy.contains(id) { parts.append("spotted it") }
        if id == result.saboteur { parts.append(result.saboteurEscaped ? "escaped" : "caught") }
        return parts.joined(separator: ", ")
    }
}

/// The name sits behind a bar, which slides off after a pause.
private struct UnmaskedName: View {
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isClear = false

    var body: some View {
        Text(name)
            .display(104, minimum: 50, weight: 900)
            .lineLimit(1)
            .overlay {
                GeometryReader { space in
                    Rectangle()
                        .fill(Palette.paper)
                        .offset(x: isShown && !reduceMotion ? space.size.width : 0)
                        .opacity(isShown && reduceMotion ? 0 : 1)
                }
                .padding(.vertical, 8)
            }
            .clipped()
            .sensoryFeedback(.impact(weight: .heavy), trigger: isClear)
            .task {
                try? await Task.sleep(for: .milliseconds(900))
                let duration = reduceMotion ? 0.15 : 0.6
                withAnimation(.easeIn(duration: duration)) { isShown = true }
                try? await Task.sleep(for: .seconds(duration))
                isClear = true
            }
    }
}

struct FinalScreen: View {
    let model: GameModel
    let view: PlayerView

    private var headline: String {
        if view.winners == [view.me] { return "You win" }
        let names = view.winners.map(view.name)
        return names.count == 1 ? "\(names[0]) wins" : names.formatted(.list(type: .and)) + " share it"
    }

    private var bestScore: Int { view.standings.first?.score ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(headline)
                            .display(70, minimum: 40, weight: 900)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(bestScore) points and nobody’s respect").bodyText(19, weight: 600)
                    }
                    if let best = view.bestAnswer { bestAnswer(best) }
                    VStack(spacing: 0) {
                        ForEach(view.standings.filter { !view.winners.contains($0.id) }) { seat in
                            HStack {
                                Text(seat.player.name)
                                Spacer()
                                Text("\(seat.score)")
                            }
                            .display(24)
                            .frame(minHeight: 40)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.ink).frame(height: 2) }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 4)
            }
            VStack(spacing: 10) {
                Button("Play again") { model.start() }.buttonStyle(BarButton())
                Button("Finish") { model.quit() }
                    .buttonStyle(BarButton(fill: Palette.paper, text: Palette.ink))
            }
        }
        .padding(.horizontal, Metrics.margin - 4)
        .padding(.bottom, 8)
    }

    private func bestAnswer(_ best: BestAnswer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(best.prompt.text).display(25, weight: 850)
            FlowLayout(spacing: 5) {
                ForEach(best.cards) { CardChip(card: $0, size: 30) }
            }
            Text("Funniest answer of the night, by \(best.author == view.me ? "you" : view.name(best.author))")
                .bodyText(15)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 3).fill(Palette.paper).hardShadow(Palette.paperShadow) }
        .rotationEffect(.degrees(-1))
    }
}
