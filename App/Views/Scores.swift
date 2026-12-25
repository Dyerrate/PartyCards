import GameRules
import SwiftUI

extension PublicTable {
    var standings: [Seat] { seats.sorted { $0.score > $1.score } }
}

struct UnmaskScreen: View {
    let model: GameModel
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    let stageHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.seatLooks) private var looks
    @State private var isOpen = false
    @State private var hasScored = false

    /// More than six rows need a smaller coffin, and everything else a little higher.
    private var isCrowded: Bool { table.seats.count > 6 }

    var body: some View {
        if let result = table.result {
            let up: CGFloat = isCrowded ? 48 : 0
            coffin(result)
            Group {
                namePlate(result).at(16, 379 - up, width: 234)
                CardView(card: result.plantedCard, width: 103, mark: .planted)
                    .rotationEffect(.degrees(6))
                    .at(268, 316 - up)
                ledger(result).at(16, 480 - up, width: 358)
            }
            .opacity(isOpen ? 1 : 0)
            // Nobody can hurry the others along in a shared game.
            Group {
                if model.isShared {
                    Text(table.round == table.rounds ? "Final scores are coming up" : "Next round is coming up")
                        .bodyText(bold: true)
                        .frame(height: 52)
                } else {
                    Button(table.round == table.rounds ? "Final scores" : "Next round") { model.skipWait() }
                        .buttonStyle(PlateButton())
                }
            }
            .at(20, stageHeight - 86, width: 350, alignment: .top)
            .thud(.impact(weight: .heavy), trigger: isOpen)
            .thud(.success, trigger: hasScored)
            .task {
                // Shut for a moment, then the lid slides off and the saboteur sits up.
                try? await Task.sleep(for: .milliseconds(1200))
                withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.65)) {
                    isOpen = true
                }
                try? await Task.sleep(for: .milliseconds(500))
                hasScored = (me.flatMap { result.points[$0] }?.total ?? 0) > 0
            }
        }
    }

    @ViewBuilder private func coffin(_ result: RoundResult) -> some View {
        // Both sizes, as measured on the boards.
        let open = isCrowded ? CGRect(x: 45, y: 114, width: 337, height: 489) : CGRect(x: 25, y: 111, width: 386, height: 594)
        let shut = isCrowded ? CGRect(x: 46, y: 143, width: 291, height: 457) : CGRect(x: 26, y: 146, width: 333, height: 555)
        let width: CGFloat = isCrowded ? 193 : 221
        if isOpen {
            Picture("coffin-open-portrait-night-behind", open.minX, open.minY, open.width, open.height)
            Figure(face: looks.face(of: result.saboteur), mood: result.saboteurEscaped ? .smug : .shock, width: width)
                .at(isCrowded ? 89 : 75, isCrowded ? 131 : 146)
                .transition(reduceMotion ? .opacity : .offset(y: 150).combined(with: .opacity))
            Picture("coffin-open-portrait-night-front", open.minX, open.minY, open.width, open.height)
        } else {
            Picture("coffin-portrait-night", shut.minX, shut.minY, shut.width, shut.height)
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
        .padding(.top, 5)
        .padding(.bottom, 6)
        .background(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom), in: shape)
        .background { shape.fill(Palette.brassLo).offset(y: 4) }
        .background { shape.fill(Palette.shadow).offset(y: 10) }
        .rotationEffect(.degrees(-2))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Scores of the round

    private func ledger(_ result: RoundResult) -> some View {
        let caught = result.spottedBy.count, others = table.seats.count - 1
        let isMe = result.saboteur == me, name = isMe ? "you" : table.name(result.saboteur)
        let head = caught == 0 ? "Nobody caught \(name)." : "\(result.saboteurEscaped ? "Only " : "")\(caught) of \(others) caught \(name)."
        let rowHeight: CGFloat = isCrowded || result.saboteurEscaped ? 34 : 37
        return VStack(spacing: 0) {
            VStack(spacing: 1) {
                Text(head).display(19, minimum: 14).lineLimit(1)
                if result.saboteurEscaped {
                    Text("Fewer than half, so \(name) \(isMe ? "walk" : "walks").").font(Fonts.interface(14, weight: 600))
                }
            }
            .padding(.bottom, 7)
            ForEach(table.standings) { seat in row(seat, result).frame(height: rowHeight) }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 3)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 6))
        .background { RoundedRectangle(cornerRadius: 6).fill(Palette.paperEdge).offset(y: 3) }
        .background { RoundedRectangle(cornerRadius: 6).fill(Palette.shadow).offset(y: 9) }
    }

    private func row(_ seat: PublicTable.Seat, _ result: RoundResult) -> some View {
        let points = result.points[seat.id]?.total ?? 0
        let answer = result.authors.first { $0.value == seat.id }?.key
        return HStack(spacing: 6) {
            Head(id: seat.id, size: 31)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(seat.player.name).font(Fonts.display(17))
                    if let answer {
                        Text("Answer \(answer + 1)").font(Fonts.interface(13, weight: 600)).foregroundStyle(Palette.mutedInk)
                    }
                }
                Text(reasons(seat.id, answer, result)).font(Fonts.interface(13, weight: 600)).foregroundStyle(Palette.mutedInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(points > 0 ? "+\(points)" : "0")
                .bodyText(bold: true)
                .foregroundStyle(points > 0 ? Palette.gain : Color(hex: 0x6A5344))
            Text("\(seat.score)").font(Fonts.display(20)).frame(minWidth: 42, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0xE6D3A8)).frame(height: 2) }
        .accessibilityElement(children: .combine)
    }

    private func reasons(_ id: PlayerID, _ answer: AnswerID?, _ result: RoundResult) -> String {
        let votes = answer.flatMap { result.funnyVotes[$0] } ?? 0
        var parts: [String] = []
        if votes > 0 { parts.append(votes == 1 ? "1 funniest vote" : "\(votes) funniest votes") }
        if result.spottedBy.contains(id) {
            parts.append("caught \(result.saboteur == me ? "you" : table.name(result.saboteur))")
        }
        if id == result.saboteur { parts.append(result.saboteurEscaped ? "got away" : "got caught") }
        if parts.isEmpty { return "No funniest votes" }
        let all = parts.joined(separator: ", ")
        return all.prefix(1).uppercased() + all.dropFirst()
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
            Button("Play again") { model.playAgain() }.buttonStyle(PlateButton())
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
