import GameRules
import SharedPlay
import SwiftUI

/// Shown while the game is held up. It never gives a reason or anyone's role.
struct StoppedScreen: View {
    let model: GameModel
    let table: PublicTable
    let me: PlayerID?
    let stageHeight: CGFloat

    private static let spill: [(x: CGFloat, y: CGFloat, turn: Double)] = [
        (198, 248, 9), (112, 246, -20), (154, 346, -7), (244, 372, 34), (48, 392, -34), (134, 452, 20),
        (222, 478, -13), (312, 466, 52), (-22, 512, -62),
    ]

    var body: some View {
        if model.isWaitingForDealer {
            Picture("part-horses", 21, 117, 351, 449)
            Picture("part-horses-reins", 55, 387, 294, 136)
            LidTop(top: 500)
            NoticeCard(
                title: "Hold your horses",
                text: "The host’s phone dropped out. The candle has stopped for everyone, for up to 15 seconds.",
                foot: "Nothing to do. Nobody loses any time.", titleSize: 36)
                .at(20, stageHeight - 288, width: 350)
        } else if model.notice == .misdeal {
            Picture("part-coffin-plain-long", 0, 143, 390, 740)
            Mourners(table: table, me: me, mood: .shock)
            ForEach(Self.spill, id: \.x) { spot in
                CardBack(width: 88).rotationEffect(.degrees(spot.turn)).at(spot.x, spot.y)
            }
            NoticeCard(
                title: "Misdeal! Again!",
                text: "This round doesn’t count and no points were lost. Fresh cards are on the way.",
                foot: "Nothing to do. Compose yourself.", titleSize: 38)
                .at(20, stageHeight - 262, width: 350)
        } else {
            TooFewScreen(model: model, table: table, me: me, stageHeight: stageHeight)
        }
    }
}

private struct TooFewScreen: View {
    let model: GameModel
    let table: PublicTable
    let me: PlayerID?
    let stageHeight: CGFloat
    @Environment(\.seatLooks) private var looks

    var body: some View {
        let others = table.others(than: me), places = Seating.round(max(5, others.count)).places
        Picture("part-coffin-plain-long", 0, 143, 390, 740)
        ForEach(Array(others.enumerated()), id: \.element.id) { index, seat in
            let spot = places[index]
            if looks.presence(of: seat.id) == .here {
                Figure(face: looks.face(of: seat.id), width: 80, isFlipped: spot.x > 195).at(spot.x - 40, spot.y - 50)
                NamePlate(name: seat.player.name, maximumWidth: 88).at(spot.x - 60, spot.y + 28, width: 120, alignment: .top)
            } else {
                Portrait(face: nil, width: 68).at(spot.x - 34, spot.y - 50)
            }
        }
        Prop("casserole", 122, 250, 150)
        NoticeCard(title: "You need four to play.", text: "Who else can you ruin?", titleSize: 36, textSize: 19)
            .at(20, stageHeight - 346, width: 350)
        VStack(spacing: 12) {
            Button("Add bots") { model.backToLobby(addingBots: true) }.buttonStyle(PlateButton())
            Button("Back to the lobby") { model.backToLobby() }.buttonStyle(PlateButton(metal: .paper))
        }
        .at(20, stageHeight - 154, width: 350)
    }
}

/// For someone without a hand: the public table and nothing else.
struct WatchingScreen: View {
    let table: PublicTable
    let place: Person.Place?
    let stageHeight: CGFloat
    @Environment(\.seatLooks) private var looks

    private var notice: (title: String, text: String, foot: String) {
        switch place {
        case .nextRound:
            ("You’re in next round", "You missed the start. You get cards as soon as this round ends.",
             "Nothing to do. Judge them quietly.")
        case .nextGame:
            ("You’re in next game", "This one’s nearly over. You get cards when the next one starts.",
             "Nothing to do. Judge them quietly.")
        case .seated, .tableFull, nil:
            ("Table’s full. Enjoy the show.", "You see everything except their cards.", "Nothing to do. Heckle quietly.")
        }
    }

    var body: some View {
        Picture("part-coffin-plain-small", 54, 143, 296, 460)
        Mourners(table: table, me: nil, showsPackets: table.phase == .build, isSmall: true)
        PromptPaper(prompt: table.prompt, width: 190, height: 96, largest: 18).at(100, 210)
        Prop("casserole", 100, 390, 190)
        Picture("part-pew", 0, stageHeight - 298, 390, 304, isFullWidth: true)
        NoticeCard(title: notice.title, text: notice.text, foot: notice.foot)
            .at(20, stageHeight - 252, width: 350)
    }
}

/// Asks before anyone walks out.
struct LeaveScreen: View {
    let model: GameModel
    let stageHeight: CGFloat
    let onStay: () -> Void
    @Environment(\.seatLooks) private var looks

    var body: some View {
        Doorway(face: looks.face(of: model.playerID), mood: .smug, size: 196, top: 58)
        Prop("sandwiches", 228, 216, 100)
        LidTop(top: 432)
        NoticeCard(
            title: "Leaving so soon?",
            text: model.isShared
                ? "The game goes on without you. Come back to this table and you’re dealt in next round."
                : "The bots will cope. This game won’t be saved.",
            foot: "At least put the sandwiches back.")
            .at(20, 470, width: 350)
        VStack(spacing: 12) {
            Button("Stay at the wake", action: onStay).buttonStyle(PlateButton())
            Button("Leave the game") { model.quit() }.buttonStyle(PlateButton(metal: .paper))
        }
        .at(20, stageHeight - 144, width: 350)
    }
}

/// Someone at the stable door, with the night behind them.
struct Doorway: View {
    let face: Face
    var mood = Face.Mood.idle
    var size: CGFloat = 212
    /// Where the door's frame starts.
    let top: CGFloat

    var body: some View {
        Picture("part-door-behind", 44, top, 312, 428)
        Figure(face: face, mood: mood, width: size).at(195 - size / 2, top + (size > 200 ? 32 : 48))
        Picture("part-door-front", 58, top + 242, 276, 188)
    }
}
