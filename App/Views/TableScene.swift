import GameRules
import SharedPlay
import SwiftUI

/// Where everyone else sits round the coffin, clockwise from your left.
enum Seating {
    /// The width of each figure, and points on the coffin's rim.
    static func round(_ count: Int) -> (size: CGFloat, places: [CGPoint]) {
        let spots: [(CGFloat, CGFloat)] = switch count {
        case ...1: [(195, 164)]
        case 2: [(47, 226), (343, 226)]
        case 3: [(50, 232), (195, 156), (340, 232)]
        case 4: [(50, 232), (127, 157), (263, 157), (340, 232)]
        case 5: [(45, 249), (105, 157), (195, 156), (285, 157), (345, 249)]
        case 6: [(43, 258), (43, 174), (131, 151), (259, 151), (347, 174), (347, 258)]
        case 7: [(43, 258), (43, 174), (115, 151), (195, 150), (275, 151), (347, 174), (347, 258)]
        default: [(43, 258), (43, 174), (105, 151), (165, 150), (225, 150), (285, 151), (347, 174), (347, 258)]
        }
        let size: CGFloat = switch count {
        case ...1: 76
        case 2: 68
        case 3...5: 60
        default: 52
        }
        return (size, spots.map { CGPoint(x: $0.0, y: $0.1) })
    }

    /// Round the smaller coffin that watchers see.
    static func small(_ count: Int) -> (size: CGFloat, places: [CGPoint]) {
        if count <= 6 {
            let spots: [(CGFloat, CGFloat)] = [(68, 353), (50, 250), (140, 156), (250, 156), (340, 250), (322, 353)]
            // With fewer people, the places nearest the foot stay empty.
            let used = switch count {
            case ...2: Array(spots[2...3])
            case 3...4: Array(spots[1...4])
            case 5: Array(spots[0...4])
            default: spots
            }
            return (60, used.map { CGPoint(x: $0.0, y: $0.1) })
        }
        let spots: [(CGFloat, CGFloat)] = [
            (66, 346), (46, 260), (46, 174), (145, 150), (245, 150), (344, 174), (344, 260), (324, 346),
        ]
        return (52, spots.prefix(count).map { CGPoint(x: $0.0, y: $0.1) })
    }

    /// Along the far edge when the coffin lies on its side.
    static func landscape(_ count: Int) -> (size: CGFloat, places: [CGPoint]) {
        let spots: [(CGFloat, CGFloat)] = switch count {
        case ...1: [(426, 104)]
        case 2: [(292, 91), (560, 117)]
        case 3: [(192, 101), (426, 104), (640, 125)]
        case 4: [(134, 116), (330, 95), (522, 114), (694, 130)]
        case 5: [(118, 119), (292, 91), (426, 104), (560, 117), (694, 130)]
        case 6: [(108, 122), (232, 109), (356, 97), (480, 109), (604, 121), (722, 133)]
        default: [(104, 122), (208, 109), (312, 93), (416, 103), (520, 113), (624, 123), (728, 134)]
        }
        return (count > 5 ? 50 : 54, spots.map { CGPoint(x: $0.0, y: $0.1) })
    }
}

extension PublicTable {
    /// Everyone else in seat order, starting after `me`. Someone watching sees all of them.
    func others(than me: PlayerID?) -> [Seat] {
        guard let mine = seats.firstIndex(where: { $0.id == me }) else { return seats }
        return Array(seats[(mine + 1)...] + seats[..<mine])
    }

    func name(_ id: PlayerID) -> String {
        seats.first { $0.id == id }?.player.name ?? ""
    }
}

/// Everyone else at the coffin, with their name plates and played envelopes.
struct Mourners: View {
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    /// The same for the whole table, so no face can point to anyone.
    var mood = Face.Mood.idle
    var showsPackets = false
    var isLandscape = false
    var isSmall = false
    @Environment(\.seatLooks) private var looks

    private struct Guest: Identifiable {
        let seat: PublicTable.Seat
        let spot: CGPoint
        var id: PlayerID { seat.id }
    }

    var body: some View {
        let others = table.others(than: me)
        let (size, places) = isLandscape ? Seating.landscape(others.count)
            : (isSmall ? Seating.small(others.count) : Seating.round(others.count))
        let guests = zip(others, places).map(Guest.init).sorted { $0.spot.y < $1.spot.y }
        ZStack(alignment: .topLeading) {
            ForEach(guests) { guest in
                mourner(guest, size: size, room: room(for: guest, among: guests))
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: table.seats.map(\.isReady))
    }

    private var stageWidth: CGFloat { isLandscape ? 844 : 390 }

    /// How wide a name plate can be before it meets its neighbour or the edge of the screen.
    private func room(for guest: Guest, among guests: [Guest]) -> CGFloat {
        let edge = min(guest.spot.x, stageWidth - guest.spot.x) * 2 - 6
        let gaps = guests.filter { $0.id != guest.id && abs($0.spot.y - guest.spot.y) < 28 }
            .map { abs($0.spot.x - guest.spot.x) - 6 }
        return min(edge, gaps.min() ?? 130, 130)
    }

    @ViewBuilder private func mourner(_ guest: Guest, size: CGFloat, room: CGFloat) -> some View {
        let spot = guest.spot, isAway = looks.presence(of: guest.id) != .here
        let hasPlayed = showsPackets && guest.seat.isReady
        let plateTop = spot.y + size * (isLandscape ? 0.17 : 0.22)
        ZStack(alignment: .topLeading) {
            Figure(face: looks.face(of: guest.id), mood: mood, width: size, isFlipped: spot.x > stageWidth / 2)
                .opacity(isAway ? 0.4 : 1)
                .at(spot.x - size / 2, spot.y - size * (isLandscape ? 0.86 : 0.78))
            if isAway { Picture("part-halo", spot.x - 24, spot.y - size * 0.78 - 6, 48, 22) }
            NamePlate(
                name: isAway ? "Back soon" : guest.seat.player.name, size: size >= 54 ? 15 : 13,
                minimumWidth: size * 0.9, maximumWidth: room, isDim: isAway)
                .at(spot.x - 100, plateTop, width: 200, alignment: .top)
            if hasPlayed {
                // Always on the same shoulder.
                Packet(width: isLandscape ? 30 : 26)
                    .rotationEffect(.degrees(7))
                    .at(spot.x + (isLandscape ? 20 : size * 0.5 - 20), isLandscape ? spot.y - size * 0.3 - 9 : plateTop - 24)
                    .transition(.offset(y: -30).combined(with: .opacity))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(guest.seat.player.name)
        .accessibilityValue(isAway ? "Back soon" : (hasPlayed ? "Finished" : ""))
    }
}

/// The table from your own seat: the closed coffin with everyone else round the far end.
struct TableScene: View {
    let table: PublicTable
    let me: PlayerID?
    var mood = Face.Mood.idle
    var showsPackets = false
    var hasNamePlate = true

    var body: some View {
        if hasNamePlate {
            Picture("coffin-portrait-day", -10, 141, 426, 755)
        } else {
            Picture("part-coffin-plain", 0, 143, 390, 701)
        }
        Mourners(table: table, me: me, mood: mood, showsPackets: showsPackets)
    }
}

/// The candle that burns down with the time left, and which part of the round this is.
struct CandleHeader: View {
    let title: String
    /// Nil while time stands still.
    var seconds: Int?
    var share: CGFloat = 1
    var detail = ""
    var isNight = false
    var isSnuffed = false
    var width: CGFloat = 350
    /// Tapping the round leads to leaving the game.
    var onDetail: () -> Void = {}

    private var isLow: Bool { share < 0.25 && !isSnuffed }
    /// The snuffer reaches 9 points past the flame, and the round takes up the last 90.
    private var hidesDetail: Bool { isSnuffed && Candle.flame(min(1, max(0, share)), width) + 9 > width - 90 }

    var body: some View {
        let share = min(1, max(0, share))
        ZStack(alignment: .topLeading) {
            Candle(share: share, isLow: isLow, isNight: isNight)
                .frame(width: width, height: 60)
                .offset(y: -8)
                .animation(isSnuffed ? nil : .linear(duration: 1), value: share)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(Fonts.display(20))
                if let seconds {
                    Text("\(seconds)")
                        .font(Fonts.display(26))
                        .monospacedDigit()
                        .foregroundStyle(isLow ? Color(hex: 0xFFB157) : Palette.brassHi)
                        .accessibilityLabel("\(seconds) seconds left")
                }
            }
            .lineLimit(1)
            .fixedSize()
            .at(0, -7, height: 34, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: onDetail) {
                Text(detail)
                    .font(Fonts.interface(14, weight: 600))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: 130, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Leave the game")
            .opacity(hidesDetail ? 0 : 1)
            .at(width - 130, -12)
            if isSnuffed { Picture("part-snuffer", Candle.flame(share, width) - 88, -7, 97, 53) }
        }
        .foregroundStyle(Palette.cream)
    }
}

private struct Candle: View, Animatable {
    var share: CGFloat
    let isLow: Bool
    let isNight: Bool

    nonisolated var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    /// Where the wax ends.
    static func end(_ share: CGFloat, _ width: CGFloat) -> CGFloat { 28 + (width - 40) * share }
    static func flame(_ share: CGFloat, _ width: CGFloat) -> CGFloat { end(share, width) + 6 }

    var body: some View {
        Canvas { context, size in
            // Drawn as on the board, where the wax starts 34 points down.
            context.translateBy(x: 0, y: 8)
            let e = Self.end(share, size.width), y: CGFloat = 34, x0: CGFloat = 22
            let wax = isLow ? Color(hex: 0xFFD097) : (isNight ? Color(hex: 0xE1DCDB) : Palette.cream)
            let shade = isLow ? Color(hex: 0xD8852B) : (isNight ? Color(hex: 0x707AB2) : Color(hex: 0xD8B47B))
            let brass = isNight ? Color(hex: 0xA9874C) : Palette.brass
            let brassLow = isNight ? Color(hex: 0x604327) : Palette.brassLo
            let brassHigh = isNight ? Color(hex: 0xD0C7C2) : Palette.brassHi
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
            }
            context.fill(box(x0, y + 2, size.width - 12 - x0, 5, 2.5), with: .color(Palette.ink.opacity(0.45)))
            var taper = Path()
            taper.move(to: CGPoint(x: x0, y: y))
            taper.addLine(to: CGPoint(x: e - 3, y: y))
            taper.addQuadCurve(to: CGPoint(x: e, y: y + 4), control: CGPoint(x: e + 1, y: y))
            taper.addLine(to: CGPoint(x: e, y: y + 6))
            taper.addQuadCurve(to: CGPoint(x: e - 4, y: y + 9), control: CGPoint(x: e, y: y + 9))
            if e - x0 > 60 {
                // Two drips.
                for (right, depth) in [(e - 9, CGFloat(4)), (e - 30, 2.5)] {
                    taper.addLine(to: CGPoint(x: right, y: y + 9))
                    taper.addQuadCurve(
                        to: CGPoint(x: right - 3.5, y: y + 9 + depth), control: CGPoint(x: right - 1, y: y + 9 + depth))
                    taper.addQuadCurve(
                        to: CGPoint(x: right - 7, y: y + 9), control: CGPoint(x: right - 6, y: y + 9 + depth))
                }
            }
            taper.addLine(to: CGPoint(x: x0, y: y + 9))
            context.fill(taper, with: .color(wax))
            context.fill(box(x0, y + 6, max(2, e - x0 - 5), 3), with: .color(shade))
            context.stroke(Path(ellipseIn: CGRect(x: 2, y: y, width: 9, height: 9)), with: .color(brassLow), lineWidth: 3)
            context.fill(box(11, y - 1, 13, 11, 3), with: .color(brass))
            context.fill(box(13, y + 7, 10, 3, 1.5), with: .color(brassLow))
            context.fill(box(13, y, 9, 2.4, 1.2), with: .color(brassHigh))
            var wick = Path()
            wick.move(to: CGPoint(x: e - 1, y: y + 3))
            wick.addQuadCurve(to: CGPoint(x: e + 4, y: y - 1), control: CGPoint(x: e + 3.5, y: y + 3))
            context.stroke(wick, with: .color(Palette.ink), lineWidth: 2)
            var fire = context
            fire.translateBy(x: e + 4, y: y + 2)
            fire.scaleBy(x: isLow ? 0.95 : 0.85, y: isLow ? 0.95 : 0.85)
            fire.fill(Path(ellipseIn: CGRect(x: -10, y: -16, width: 20, height: 20)), with: .color(Palette.flame.opacity(0.22)))
            fire.fill(Self.tongue(1), with: .color(Palette.flame))
            fire.fill(Self.tongue(0.56).offsetBy(dx: 0.3, dy: 0), with: .color(Palette.brassHi))
        }
    }

    private static func tongue(_ k: CGFloat) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        return Path { path in
            path.move(to: p(0, 0))
            path.addCurve(to: p(-5, -7.5), control1: p(-5, 0), control2: p(-6.5, -4))
            path.addCurve(to: p(1, -16), control1: p(-3.8, -10.5), control2: p(-0.5, -11.5))
            path.addCurve(to: p(5.5, -4.5), control1: p(5, -11.5), control2: p(6.5, -8))
            path.addCurve(to: p(0, 0), control1: p(4.8, -1.5), control2: p(3, 0))
        }
    }
}
