import GameRules
import SharedPlay
import SwiftUI

/// The table as an ellipse on the stage, with the arc the other players sit along.
struct TableShape {
    var center: CGPoint
    var radius: CGSize
    /// Degrees. 180 is your left and 0 is your right.
    var seats: (from: Double, to: Double) = (180, 0)
    var stageWidth: CGFloat = 390
    var isLandscape = false

    static let play = TableShape(center: CGPoint(x: 195, y: 230), radius: CGSize(width: 158, height: 150))
    static let reveal = TableShape(center: CGPoint(x: 195, y: 314), radius: CGSize(width: 158, height: 220))
    static let landscape = TableShape(
        center: CGPoint(x: 422, y: 214), radius: CGSize(width: 370, height: 130),
        seats: (114, 62), stageWidth: 844, isLandscape: true)
}

struct TableTop: View {
    let shape: TableShape
    var wood = WoodColors.day
    private let thickness: CGFloat = 26
    /// Extra canvas on every side, so a wide table reaches the edges of a screen wider than the stage.
    private let bleed: CGFloat = 60

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: bleed, y: bleed)
            let c = shape.center, r = shape.radius
            let top = Path(ellipseIn: CGRect(x: c.x - r.width, y: c.y - r.height, width: r.width * 2, height: r.height * 2))
            context.fill(top.offsetBy(dx: 0, dy: thickness), with: .color(wood.rim))
            context.fill(top, with: .radialGradient(
                Gradient(colors: [wood.light, wood.dark]),
                center: CGPoint(x: c.x - r.width * 0.24, y: c.y - r.height * 0.56),
                startRadius: 0, endRadius: max(r.width, r.height) * 1.8))
            var grain = context
            grain.clip(to: top)
            for y in stride(from: c.y - r.height * 0.75, to: c.y + r.height, by: r.height / 3) {
                var line = Path()
                line.move(to: CGPoint(x: c.x - r.width, y: y))
                line.addQuadCurve(to: CGPoint(x: c.x + r.width, y: y), control: CGPoint(x: c.x, y: y + 9))
                grain.stroke(line, with: .color(wood.grain.opacity(0.45)), lineWidth: 3)
            }
            let inner = CGRect(
                x: c.x - r.width + 5, y: c.y - r.height + 5, width: r.width * 2 - 10, height: r.height * 2 - 10)
            context.stroke(Path(ellipseIn: inner), with: .color(.white.opacity(0.16)), lineWidth: 4)
        }
        .padding(-bleed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The table from your own seat, with everyone else round the far side in seat order.
struct TableScene: View {
    let table: PublicTable
    /// Nil for someone who is only watching.
    let me: PlayerID?
    var shape = TableShape.play
    /// Answers on the table beside the seats. Every packet is the same.
    var showsPackets = true

    @Environment(\.seatLooks) private var looks

    private struct Place: Identifiable {
        let id: PlayerID
        let name: String
        let presence: Person.Presence
        let hasPlayed: Bool
        let position: CGPoint
        let sine: Double
        let index: Int
    }

    private var headSize: CGFloat { shape.isLandscape ? 50 : (table.seats.count > 6 ? 54 : 62) }

    private var places: [Place] {
        let mine = table.seats.firstIndex { $0.id == me }
        let others = mine.map { Array(table.seats[($0 + 1)...] + table.seats[..<$0]) } ?? table.seats
        let steps = Double(max(1, others.count - 1))
        return others.enumerated().map { index, seat in
            let degrees = shape.seats.from + (shape.seats.to - shape.seats.from) * Double(index) / steps
            let sine = sin(degrees * .pi / 180), cosine = cos(degrees * .pi / 180)
            let x = shape.center.x + shape.radius.width * 1.02 * cosine
            let y = shape.center.y - shape.radius.height * sine - (sine > 0.2 ? 10 : 0)
            return Place(
                id: seat.id, name: seat.player.name, presence: looks.presence(of: seat.id), hasPlayed: seat.isReady,
                position: CGPoint(x: min(max(x, headSize / 2 + 1), shape.stageWidth - headSize / 2 - 1), y: y),
                sine: sine, index: index)
        }
    }

    var body: some View {
        let places = places
        ZStack(alignment: .topLeading) {
            Ellipse()
                .fill(Palette.roomGlow.opacity(0.6))
                .frame(width: shape.radius.width * 3, height: shape.radius.height * 2)
                .position(x: shape.center.x, y: shape.center.y - shape.radius.height)
                .accessibilityHidden(true)
            // Players on the far side sit behind the table, and those at the sides in front.
            ForEach(places.filter { $0.sine > 0.2 }) { head($0) }
            TableTop(shape: shape)
            ForEach(places.filter { $0.sine <= 0.2 }) { head($0) }
            ForEach(places) { label($0) }
            if showsPackets {
                ForEach(places.filter(\.hasPlayed)) { place in
                    Packet()
                        .rotationEffect(.degrees(Double(place.index * 17 % 24 - 10)))
                        .position(packetPosition(place))
                        .transition(.offset(y: -30).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: places.map(\.hasPlayed))
    }

    private func head(_ place: Place) -> some View {
        PlayerFace(id: place.id, size: headSize, isFlipped: place.position.x > shape.center.x + 20)
            .position(x: place.position.x, y: place.position.y - 6 + headSize * 0.04)
    }

    /// Seven backs, whatever the player holds, so the fan can't give away what they played.
    private func label(_ place: Place) -> some View {
        let isBackSoon = place.presence == .backSoon
        return ZStack {
            ForEach(0..<7, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Palette.ink)
                    .overlay { RoundedRectangle(cornerRadius: 2.5).strokeBorder(Palette.cream, lineWidth: 1.8) }
                    .frame(width: 12, height: 18)
                    .rotationEffect(.degrees(Double(index - 3) * 13), anchor: UnitPoint(x: 0.5, y: 1.6))
            }
            Text(isBackSoon ? "Back soon" : place.name)
                .font(Fonts.interface(13, weight: 800))
                .foregroundStyle(isBackSoon ? Palette.ink : Palette.cream)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(isBackSoon ? Palette.cream : Palette.ink, in: Capsule())
                .fixedSize()
                .offset(x: labelShift(place, text: isBackSoon ? "Back soon" : place.name), y: 15)
        }
        .position(x: place.position.x, y: place.position.y + headSize / 2 - 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.name)
        .accessibilityValue(isBackSoon ? "Back soon" : (place.hasPlayed && showsPackets ? "Finished" : ""))
    }

    /// Moves a long name in from the edge of the screen. The width is an estimate, on the wide side.
    private func labelShift(_ place: Place, text: String) -> CGFloat {
        let half = (CGFloat(text.count) * 8 + 16) / 2, x = place.position.x
        return min(max(x, half), shape.stageWidth - half) - x
    }

    private func packetPosition(_ place: Place) -> CGPoint {
        let x = place.position.x, y = place.position.y, half = headSize / 2
        let isLeft = x <= shape.center.x + 20
        let side: CGFloat = isLeft ? 1 : -1
        if table.seats.count > 6 {
            return CGPoint(x: isLeft ? x + half + 3 : x - half - 3, y: y - 9)
        }
        if shape.isLandscape { return CGPoint(x: x + half + 11, y: y + 9) }
        // Beside the head, because the prompt covers the table below it.
        if place.sine > 0.8 { return CGPoint(x: x + side * (half + 11), y: y + 9) }
        if place.sine <= 0.2 { return CGPoint(x: x + side * (half + 12), y: y + 5) }
        return CGPoint(x: x + side * 8, y: y + half + 32)
    }
}
