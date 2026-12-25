import GameRules
import SwiftUI

extension PublicTable {
    func name(_ id: PlayerID) -> String {
        seats.first { $0.id == id }?.player.name ?? ""
    }

    var standings: [Seat] { seats.sorted { $0.score > $1.score } }
}

struct UnmaskScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    let stageHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUnmasked = false
    @State private var hasScored = false

    var body: some View {
        if let result = table.result {
            Spotlight(from: 215...305, to: 140...395, height: 364).opacity(isUnmasked ? 1 : 0)
            PlayerFace(id: result.saboteur, size: 190, isFlipped: true)
                .offset(y: isUnmasked || reduceMotion ? 0 : 200)
                .opacity(isUnmasked ? 1 : 0)
                .at(188, 100)
            TableTop(
                shape: TableShape(center: CGPoint(x: 195, y: 364), radius: CGSize(width: 270, height: 80)),
                wood: .night)
            Palette.night.at(-60, 378, width: 510, height: stageHeight)
            VStack(alignment: .leading, spacing: 0) {
                Text("The saboteur was").bodyText(18, bold: true)
                Text(table.name(result.saboteur))
                    .display(74, minimum: 34)
                    .lineLimit(1)
                    .opacity(isUnmasked ? 1 : 0)
            }
            .at(24, 60, width: 200)
            answer(result).opacity(isUnmasked ? 1 : 0).at(20, 266, width: 350, height: 108)
            VStack(spacing: 6) {
                Text(verdict(result)).bodyText(17, bold: true).multilineTextAlignment(.center)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(table.standings) { seat in row(seat, result) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .opacity(isUnmasked ? 1 : 0)
            .at(20, 392, width: 350, height: stageHeight - 504, alignment: .top)
            // Nobody can hurry the others along in a shared game.
            Group {
                if model.isShared {
                    Text(table.round == table.rounds ? "Final scores are coming up" : "Next round is coming up")
                        .bodyText(bold: true)
                } else {
                    Button(table.round == table.rounds ? "Final scores" : "Next round") { model.skipWait() }
                        .buttonStyle(ChunkyButton())
                }
            }
                .at(20, stageHeight - 100, width: 350, alignment: .top)
                .sensoryFeedback(.impact(weight: .heavy), trigger: isUnmasked)
                .sensoryFeedback(.success, trigger: hasScored)
                .task {
                    // Dark for a moment, then the saboteur pops up from behind the table.
                    try? await Task.sleep(for: .milliseconds(1200))
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.6)) {
                        isUnmasked = true
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                    hasScored = (me.flatMap { result.points[$0] }?.total ?? 0) > 0
                }
        }
    }

    @ViewBuilder private func answer(_ result: RoundResult) -> some View {
        if let answer = table.answers.first(where: { result.authors[$0.id] == result.saboteur }) {
            HStack(spacing: 10) {
                ForEach(Array(answer.cards.enumerated()), id: \.element.id) { index, card in
                    CardTile(
                        card: card, textSize: answer.cards.count == 3 ? 19 : 24, minimumSize: 15,
                        shape: Corners.card, mark: card == result.plantedCard ? .planted : .none)
                        .rotationEffect(.degrees(index.isMultiple(of: 2) ? -2 : 2))
                }
            }
        }
    }

    private func verdict(_ result: RoundResult) -> String {
        let caught = result.spottedBy.count, others = table.seats.count - 1
        guard result.saboteurEscaped else { return "\(caught) of \(others) caught it. No escape this time." }
        let count = caught == 0 ? "Nobody caught it." : "Only \(caught) of \(others) caught it."
        return count + (result.saboteur == me ? " You escape!" : " \(table.name(result.saboteur)) escapes!")
    }

    private func row(_ seat: PublicTable.Seat, _ result: RoundResult) -> some View {
        let points = result.points[seat.id]?.total ?? 0
        return HStack(spacing: 8) {
            PlayerFace(id: seat.id, size: 32)
            Text(seat.player.name).display(20, minimum: 15).lineLimit(1)
            Text(reasons(seat.id, result)).bodyText(14).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text(points > 0 ? "+\(points)" : "0").bodyText(bold: true).foregroundStyle(Palette.points)
            Text("\(seat.score)").display(21).frame(minWidth: 44, alignment: .trailing)
        }
        .frame(minHeight: 42)
        .accessibilityElement(children: .combine)
    }

    private func reasons(_ id: PlayerID, _ result: RoundResult) -> String {
        guard let answer = result.authors.first(where: { $0.value == id })?.key else { return "" }
        let laughs = result.funnyVotes[answer] ?? 0
        var parts = ["#\(answer + 1)"]
        if laughs > 0 { parts.append(laughs == 1 ? "1 laugh" : "\(laughs) laughs") }
        if result.spottedBy.contains(id) { parts.append("spotted it") }
        if id == result.saboteur { parts.append(result.saboteurEscaped ? "escaped" : "caught") }
        return parts.joined(separator: ", ")
    }
}

struct FinalScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    let stageHeight: CGFloat

    private var headline: String {
        if let me, table.winners == [me] { return "You win" }
        let names = table.winners.map { table.name($0) }
        return names.count == 1 ? "\(names[0]) wins" : names.formatted(.list(type: .and)) + " share it"
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(headline)
                .display(58, minimum: 26)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Text("\(table.standings.first?.score ?? 0) points and nobody’s respect").bodyText(17)
        }
        .multilineTextAlignment(.center)
        .at(20, 0, width: 350, height: 96, alignment: .top)
        winners.at(0, 100, width: 390, height: 190, alignment: .bottom)
        TableTop(shape: TableShape(center: CGPoint(x: 195, y: 334), radius: CGSize(width: 250, height: 110)))
        Palette.room.at(-60, 396, width: 510, height: stageHeight)
        // The list starts lower when the best answer is a tall one.
        VStack(spacing: 12) {
            VStack {
                if let best = table.bestAnswer { bestAnswer(best) }
            }
            .frame(width: 330)
            .frame(minHeight: 174, alignment: .top)
            .layoutPriority(1)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(table.standings.filter { !table.winners.contains($0.id) }) { seat in
                        HStack(spacing: 10) {
                            PlayerFace(id: seat.id, size: 31)
                            Text(seat.player.name)
                            Spacer()
                            Text("\(seat.score)")
                        }
                        .display(22)
                        .frame(minHeight: 37)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .at(28, 266, width: 334, height: stageHeight - 418, alignment: .top)
        VStack(spacing: 4) {
            Button("Play again") { model.playAgain() }.buttonStyle(ChunkyButton())
            Button { model.quit() } label: {
                Text("Finish").bodyText(bold: true).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .at(20, stageHeight - 142, width: 350)
    }

    /// Everyone who shares the win, each with a crown.
    private var winners: some View {
        let size: CGFloat = table.winners.count == 1 ? 170 : max(60, 330 / CGFloat(table.winners.count))
        return HStack(spacing: 4) {
            ForEach(table.winners, id: \.self) { id in
                PlayerFace(id: id, size: size)
                    .overlay(alignment: .top) {
                        Crown().fill(Color(hex: 0xFFC42E))
                            .frame(width: size * 0.47, height: size * 0.3)
                            .offset(y: -size * 0.1)
                    }
            }
        }
        .accessibilityHidden(true)
    }

    private func bestAnswer(_ best: BestAnswer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(best.prompt.text).display(20)
            FlowLayout(spacing: 5) {
                ForEach(best.cards) { CardChip(card: $0, size: 20) }
            }
            Text("Funniest answer of the night, by \(best.author == me ? "you" : best.authorName)")
                .bodyText(14)
        }
        .foregroundStyle(Palette.ink)
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solid(Palette.cream, edge: Palette.creamEdge, in: Corners.paper, depth: 4, drop: 5)
        .rotationEffect(.degrees(-1.5))
    }
}

private struct Crown: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn on an 80 by 50 grid.
        let points: [(CGFloat, CGFloat)] = [(8, 46), (2, 8), (22, 24), (40, 2), (58, 24), (78, 8), (72, 46)]
        return Path { path in
            path.addLines(points.map {
                CGPoint(x: rect.minX + $0.0 / 80 * rect.width, y: rect.minY + $0.1 / 50 * rect.height)
            })
            path.closeSubpath()
        }
    }
}
