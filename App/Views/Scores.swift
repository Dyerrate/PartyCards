import GameRules
import SwiftUI

extension PublicTable {
    var standings: [Seat] { seats.sorted { $0.score > $1.score } }
}

/// The unmask, part one: who it was, and who caught them.
struct UnmaskScreen: View {
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    let stageHeight: CGFloat
    /// Turns over to the points, on this phone only.
    let onPoints: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.seatLooks) private var looks
    @State private var isOpen = false

    var body: some View {
        if let result = table.result {
            coffin(result)
            Group {
                namePlate(result).at(16, 452, width: 234)
                CardView(card: result.plantedCard, width: 126, mark: .planted).rotationEffect(.degrees(6)).at(246, 352)
                verdict(result).at(16, 574, width: 358)
            }
            .opacity(isOpen ? 1 : 0)
            Button("See the points", action: onPoints)
                .buttonStyle(PlateButton())
                .at(20, stageHeight - 86, width: 350)
                .thud(.impact(weight: .heavy), trigger: isOpen)
                .task {
                    // Shut for a moment, then the lid slides off and the saboteur sits up.
                    try? await Task.sleep(for: .milliseconds(1200))
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.65)) {
                        isOpen = true
                    }
                }
        }
    }

    @ViewBuilder private func coffin(_ result: RoundResult) -> some View {
        if isOpen {
            Picture("coffin-open-portrait-night-behind", 10, 96, 433, 666)
            Figure(face: looks.face(of: result.saboteur), mood: result.saboteurEscaped ? .smug : .shock, width: 248)
                .at(66, 135)
                .transition(reduceMotion ? .opacity : .offset(y: 150).combined(with: .opacity))
            Picture("coffin-open-portrait-night-front", 10, 96, 433, 666)
        } else {
            Picture("coffin-portrait-night", 11, 135, 373, 622)
        }
    }

    private func namePlate(_ result: RoundResult) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11), name = table.name(result.saboteur)
        let size = min(52, 210 / max(0.1, TextFit.width(name, 1)))
        return VStack(spacing: 0) {
            Text("The saboteur was").bodyText(15, bold: true)
            Lines(lines: [name], size: size, lineHeight: 1).frame(height: 52)
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity)
        .padding(.top, 7)
        .padding(.bottom, 6)
        .background(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom), in: shape)
        .background { shape.fill(Palette.brassLo).offset(y: 4) }
        .background { shape.fill(Palette.shadow).offset(y: 10) }
        .rotationEffect(.degrees(-2))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// How many caught them, with everyone who could, so the count can be checked by eye.
    private func verdict(_ result: RoundResult) -> some View {
        let voters = table.seats.filter { $0.id != result.saboteur }, caught = result.spottedBy.count
        let isMe = result.saboteur == me, name = isMe ? "you" : table.name(result.saboteur)
        let head = voters.count == 1 && voters.first?.id == me
            ? "You \(caught == 1 ? "caught" : "missed") \(name)."
            : (caught == 0 ? "Nobody" : "\(result.saboteurEscaped ? "Only " : "")\(caught) of \(voters.count)") + " caught \(name)."
        return VStack(spacing: 0) {
            Text(head).display(25, minimum: 16).lineLimit(1)
            Text(result.saboteurEscaped
                 ? "Fewer than half, so \(name) \(isMe ? "walk" : "walks")." : "Half or more, so no points for escaping.")
                .bodyText()
                .padding(.top, 2)
                .padding(.bottom, 11)
            HStack(spacing: voters.count > 5 ? 10 : 14) {
                ForEach(voters.filter { result.spottedBy.contains($0.id) }) { voter($0, hasCaught: true, name) }
                ForEach(voters.filter { !result.spottedBy.contains($0.id) }) { voter($0, hasCaught: false, name) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .slipPaper()
    }

    private func voter(_ seat: PublicTable.Seat, hasCaught: Bool, _ name: String) -> some View {
        Head(id: seat.id, size: 36)
            .opacity(hasCaught ? 1 : 0.5)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: hasCaught ? "checkmark" : "xmark")
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(hasCaught ? Palette.ink : Palette.paper)
                    .frame(width: 18, height: 18)
                    .background(hasCaught ? Palette.brass : Palette.nothing, in: Circle())
                    .offset(x: 5, y: 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(seat.id == me ? "You" : seat.player.name) \(hasCaught ? "caught" : "missed") \(name)")
    }
}

/// The unmask, part two: one line for each way to score, then everyone's points.
struct PointsScreen: View {
    let table: PublicTable
    /// Nil for someone who is only watching.
    let hand: PlayerView?
    let stageHeight: CGFloat
    @State private var hasScored = false

    private let rules = RuleSet()

    private struct Line: Identifiable {
        enum Mark { case kiss, glove, me }
        let id: Mark
        let title: String
        let text: String
        let points: Int
    }

    private var rowHeight: CGFloat { table.seats.count > 7 ? 36 : 40 }

    var body: some View {
        LidTop(top: 300, isNight: true)
        if let result = table.result {
            // The two papers share out whatever room is left.
            let list = 39 + CGFloat(table.seats.count) * rowHeight, mine: CGFloat = hand == nil ? 0 : 202
            let room = stageHeight - 100 - 108 - mine - list - 20
            let gap = max(10, min(30, room / 2)), top = 108 + max(0, min(60, (room - gap) / 3))
            VStack(spacing: gap) {
                if let hand { receipt(lines(hand, result), result.points[hand.me]?.total ?? 0) }
                everyone(result)
            }
            .at(16, top, width: 358)
            // Nobody can hurry the others along.
            Text(table.round == table.rounds ? "Final scores are coming up" : "Next round is coming up")
                .bodyText(bold: true)
                .at(20, stageHeight - 86, width: 350, height: 52, alignment: .center)
                .thud(.success, trigger: hasScored)
                .task { hasScored = (hand.flatMap { result.points[$0.me] }?.total ?? 0) > 0 }
        }
    }

    // MARK: Your own points

    /// A line that earned nothing still shows, so people learn what they missed.
    private func lines(_ hand: PlayerView, _ result: RoundResult) -> [Line] {
        let times = table.pointsMultiplier, earned = result.points[hand.me] ?? PointsEarned()
        let votes = hand.myAnswer.flatMap { result.funnyVotes[$0] } ?? 0
        let funny = Line(
            id: .kiss, title: "\(votes == 0 ? "No" : "\(votes)") vote\(votes == 1 ? "" : "s") for funniest",
            text: "\(rules.pointsPerFunnyVote * times) points for each vote", points: earned.funny)
        if result.saboteur == hand.me {
            return [funny, Line(
                id: .me, title: result.saboteurEscaped ? "You got away with it" : "They caught you",
                text: "\(rules.pointsForEscaping * times) points if fewer than half catch you. "
                    + "\(result.spottedBy.count) of \(table.seats.count - 1) did.",
                points: earned.escaping)]
        }
        let name = table.name(result.saboteur), pick = hand.mySaboteurVote.flatMap { result.authors[$0] }
        let title = switch pick {
        case nil: "You didn’t pick anyone"
        case result.saboteur: "You caught \(name)"
        case let other?: "You picked \(table.name(other)). It was \(name)."
        }
        return [funny, Line(
            id: .glove, title: title, text: "\(rules.pointsForSpotting * times) points for a right guess", points: earned.spotting)]
    }

    private func receipt(_ lines: [Line], _ total: Int) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Your points").font(Fonts.display(24)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if table.pointsMultiplier > 1 {
                    Text("Last round: double")
                        .font(Fonts.display(16))
                        .foregroundStyle(Palette.cream)
                        .padding(.horizontal, 10)
                        .frame(height: 27)
                        .background(Palette.velvet, in: RoundedRectangle(cornerRadius: 6))
                        .background { RoundedRectangle(cornerRadius: 6).fill(Palette.velvetLo).offset(y: 3) }
                }
            }
            .frame(height: 28)
            .padding(.bottom, 8)
            ForEach(lines) { line in
                Rectangle().fill(Palette.ledgerLine).frame(height: 2)
                HStack(spacing: 9) {
                    mark(line.id).frame(width: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.title).font(Fonts.interface(17, weight: 800)).lineLimit(1).minimumScaleFactor(0.75)
                        Text(line.text)
                            .font(Fonts.interface(14, weight: 600))
                            .foregroundStyle(Palette.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Text(line.points > 0 ? "+\(line.points)" : "0")
                        .font(Fonts.display(24))
                        .foregroundStyle(line.points > 0 ? Palette.gain : Palette.nothing)
                        .fixedSize()
                }
                .padding(.vertical, 4)
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
            }
            Rectangle().frame(height: 3)
            HStack {
                Text("This round").font(Fonts.display(20))
                Spacer(minLength: 0)
                Text(total > 0 ? "+\(total)" : "0").font(Fonts.display(27))
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 9)
        .slipPaper()
    }

    /// The same pictures as in the two votes.
    @ViewBuilder private func mark(_ mark: Line.Mark) -> some View {
        switch mark {
        case .kiss: Image("part-kiss").resizable().frame(width: 30, height: 27).accessibilityHidden(true)
        case .glove: Image("part-glove").resizable().frame(width: 40, height: 22).accessibilityHidden(true)
        case .me: if let hand { Head(id: hand.me, size: 30) }
        }
    }

    // MARK: Everyone

    private func everyone(_ result: RoundResult) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Text("Everyone").font(Fonts.display(19)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("Round").frame(width: 62, alignment: .trailing)
                Text("Total").frame(width: 50, alignment: .trailing)
            }
            .font(Fonts.interface(13, weight: 800))
            .foregroundStyle(Palette.mutedInk)
            .frame(height: 21)
            .padding(.bottom, 5)
            ForEach(table.standings) { seat in row(seat, result).frame(height: rowHeight).padding(.horizontal, -8) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 3)
        .slipPaper()
    }

    private func row(_ seat: PublicTable.Seat, _ result: RoundResult) -> some View {
        let points = result.points[seat.id]?.total ?? 0, isMe = seat.id == hand?.me
        return HStack(spacing: 7) {
            Head(id: seat.id, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(seat.player.name + (isMe ? " (you)" : "")).font(Fonts.display(17))
                Text(reasons(seat.id, result)).font(Fonts.interface(13, weight: 600)).foregroundStyle(Palette.mutedInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(points > 0 ? "+\(points)" : "0")
                .font(Fonts.interface(17, weight: 800))
                .foregroundStyle(points > 0 ? Palette.gain : Palette.nothing)
                .fixedSize()
            Text(seat.score.formatted(.number.locale(Locale(identifier: "en_US"))))
                .font(Fonts.display(20))
                .fixedSize()
                .frame(minWidth: 50, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(isMe ? Palette.brass.opacity(0.28) : .clear)
        .overlay(alignment: .top) { Rectangle().fill(Palette.ledgerLine).frame(height: 2) }
        .accessibilityElement(children: .combine)
    }

    /// Never says who gave a vote for funniest.
    private func reasons(_ id: PlayerID, _ result: RoundResult) -> String {
        let answer = result.authors.first { $0.value == id }?.key
        let votes = answer.flatMap { result.funnyVotes[$0] } ?? 0
        var parts: [String] = []
        if votes > 0 { parts.append(votes == 1 ? "1 funniest vote" : "\(votes) funniest votes") }
        if result.spottedBy.contains(id) {
            parts.append("caught \(result.saboteur == hand?.me ? "you" : table.name(result.saboteur))")
        }
        if id == result.saboteur { parts.append(result.saboteurEscaped ? "got away" : "got caught") }
        if parts.isEmpty { return "Nothing this time" }
        let all = parts.joined(separator: ", ")
        return all.prefix(1).uppercased() + all.dropFirst()
    }
}

private extension View {
    /// Plain paper, for sums.
    func slipPaper() -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return foregroundStyle(Palette.ink)
            .background(Palette.paper, in: shape)
            .background { shape.fill(Palette.paperEdge).offset(y: 3) }
            .background { shape.fill(Palette.shadow).offset(y: 9) }
    }
}

struct FinalScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    let stageHeight: CGFloat
    @Environment(\.seatLooks) private var looks

    private var isTie: Bool { table.winners.count > 1 }
    /// Everything below the title sits lower when it takes two lines.
    private var down: CGFloat { isTie ? 20 : 0 }

    private var headline: String {
        let names = table.winners.map { table.name($0) }
        if !isTie { return table.winners.first == me ? "You win" : "\(names.first ?? "") wins" }
        return names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) + " tie"
    }

    var body: some View {
        let title = TextFit.prompt(headline, width: 350, height: isTie ? 86 : 60, largest: isTie ? 41 : 54, smallest: 20, lineHeight: 1.02)
        Prop("confetti", 0, 128 + down, 390)
        Lines(lines: title.lines, size: title.size, lineHeight: 1.02)
            .accessibilityAddTraits(.isHeader)
            .at(20, 61, width: 350, height: isTie ? 86 : 56, alignment: .center)
        hero
        VStack(spacing: 14) {
            if let best = table.bestAnswer { keepsake(best).rotationEffect(.degrees(-1.2)) }
            // One column would run into the buttons with many players, or under a long funniest answer.
            ViewThatFits(in: .vertical) {
                if table.seats.count - table.winners.count <= 5 { rest(columns: 1) }
                ScrollView { rest(columns: 2) }.scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: 326)
        }
        .at(24, 411 + down, width: 342, height: stageHeight - 100 - 411 - down, alignment: .top)
        HStack(spacing: 10) {
            Button("Finish") { model.quit() }.buttonStyle(PlateButton(metal: .paper, padding: 20)).frame(width: 122)
            Button("Play again") { model.backToLobby() }.buttonStyle(PlateButton())
        }
        .at(20, stageHeight - 86, width: 350)
    }

    /// The winner in a wreath, or everyone who shares the win under one crown.
    private var hero: some View {
        let x: CGFloat = isTie ? 50 : 45, y: CGFloat = isTie ? 149 : 122, size: CGFloat = isTie ? 290 : 300
        let score = (table.standings.first?.score ?? 0).formatted(.number.locale(Locale(identifier: "en_US")))
        return ZStack(alignment: .topLeading) {
            Picture("wreath-back", x, y, size, size * 296 / 300)
            switch table.winners.count {
            case ...1:
                if let winner = table.winners.first { figure(winner, .laugh, x + 42, y + 15, 216) }
                Prop("crown", x + 92, y - 7, 112)
            case 2:
                figure(table.winners[1], .smug, x + 120, y + 49, 178, isFlipped: true)
                figure(table.winners[0], .laugh, x - 6, y + 51, 178)
                Prop("crown", x + 85, y, 120)
            default:
                let step = 230 / CGFloat(table.winners.count - 1)
                ForEach(Array(table.winners.enumerated()), id: \.element) { index, id in
                    figure(id, .laugh, x - 35 + CGFloat(index) * step, y + 90, 130)
                }
                Prop("crown", x + 95, y + 20, 100)
            }
            LidTop(top: isTie ? 384 : 365)
            Picture("wreath-front", x, y, size, size * 296 / 300)
            Sash(text: isTie ? "\(score) each, one crown" : "\(score) points, zero respect")
                .at(x, y, width: size, height: size)
        }
        .accessibilityHidden(true)
    }

    private func figure(_ id: PlayerID, _ mood: Face.Mood, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, isFlipped: Bool = false) -> some View {
        Figure(face: looks.face(of: id), mood: mood, width: size, isFlipped: isFlipped).at(x, y)
    }

    private func keepsake(_ best: BestAnswer) -> some View {
        Paper(drop: 8) { keepsakeWords(best) }
    }

    private func keepsakeWords(_ best: BestAnswer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Funniest answer of the night, by \(best.author == me ? "you" : best.authorName)")
                .font(Fonts.interface(14, weight: 600))
                .foregroundStyle(Palette.mutedInk)
            let words = TextFit.prompt(best.prompt.text, width: 296, height: 48, largest: 20, smallest: 14, lineHeight: 1.08)
            Lines(lines: words.lines, size: words.size, lineHeight: 1.08, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(best.cards) { Slip(card: $0, room: 300) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 5)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Everyone but the winners, down the first column and then the second.
    private func rest(columns count: Int) -> some View {
        let others = table.standings.filter { !table.winners.contains($0.id) }
        let isTight = count > 1, gap: CGFloat = 16, space: CGFloat = isTight ? 5 : 8, largest: CGFloat = isTight ? 17 : 20
        let rank: CGFloat = isTight ? 14 : 18, head: CGFloat = isTight ? 28 : 30
        let score = others.map { TextFit.width(points($0), largest) }.max() ?? 0
        let room = (326 - gap * CGFloat(count - 1)) / CGFloat(count) - rank - head - score - 3 * space - 2
        // One size for every name, small enough for the longest.
        let longest = others.map { TextFit.width($0.player.name, 1) }.max() ?? 1
        let size = max(11, min(largest, room / max(longest, 0.1)))
        let rows = (others.count + count - 1) / count
        return HStack(alignment: .top, spacing: gap) {
            ForEach(0..<count, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(others.dropFirst(column * rows).prefix(rows)) { seat in
                        HStack(spacing: space) {
                            Text("\(1 + table.seats.count { $0.score > seat.score })")
                                .foregroundStyle(Palette.brassHi)
                                .frame(width: rank)
                            Head(id: seat.id, size: head)
                            Text(seat.player.name)
                                .font(Fonts.display(size))
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(points(seat)).fixedSize()
                        }
                        .font(Fonts.display(largest))
                        .lineLimit(1)
                        .frame(height: 31)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func points(_ seat: PublicTable.Seat) -> String {
        seat.score.formatted(.number.locale(Locale(identifier: "en_US")))
    }
}

/// Words along the wreath's ribbon, which sags a little. Drawn on the wreath's own 300 point grid.
private struct Sash: View {
    let text: String

    var body: some View {
        Canvas { context, size in
            let k = size.width / 300
            context.scaleBy(x: k, y: k)
            let full = TextFit.width(text, 17), font = min(17, 17 * 214 / max(1, full))
            var x = 150 - full * font / 17 / 2
            for letter in text {
                let width = TextFit.width(String(letter), font), middle = x + width / 2
                let t = (middle - 150) / 110
                var place = context
                place.translateBy(x: middle, y: 268 - 9 * t * t - 6)
                place.rotate(by: .radians(-0.16 * t))
                place.draw(Text(String(letter)).font(Fonts.display(font)).foregroundStyle(Palette.ink), at: .zero)
                x += width
            }
        }
    }
}
