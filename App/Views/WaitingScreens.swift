import GameRules
import SharedPlay
import SwiftUI

private extension TableShape {
    /// Low on the screen, with room for a message above.
    static let low = TableShape(center: CGPoint(x: 195, y: 464), radius: CGSize(width: 158, height: 200))
}

private struct Message: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Text(title).display(42, minimum: 30).accessibilityAddTraits(.isHeader)
            Text(text).bodyText(17)
        }
        .multilineTextAlignment(.center)
        .at(24, 52, width: 342, alignment: .top)
    }
}

/// Shown while the game is held up. It never gives a reason or anyone's role.
struct StoppedScreen: View {
    let model: GameModel
    let table: PublicTable
    let me: PlayerID?
    let stageHeight: CGFloat

    private static let spill: [(x: CGFloat, y: CGFloat, turn: Double)] = [
        (132, 442, -24), (192, 492, 12), (258, 440, 38), (162, 552, 65), (248, 546, -12), (202, 412, -50),
    ]

    var body: some View {
        TableScene(table: table, me: me, shape: .low, showsPackets: false)
        if model.isWaitingForDealer {
            Message(
                title: "Hold your horses",
                text: "The dealer’s phone lost the call. Everything is frozen for up to 15 seconds, so nobody loses time.")
        } else if model.notice == .misdeal {
            Message(
                title: "Misdeal! Again!",
                text: "This round doesn’t count. Nobody lost any points, and fresh cards are on the way.")
            ForEach(Self.spill, id: \.x) { spot in
                Packet(width: 44).rotationEffect(.degrees(spot.turn)).position(x: spot.x, y: spot.y)
            }
            .accessibilityHidden(true)
        } else {
            Message(
                title: "Too quiet in here",
                text: "You need four to play. Who else can you ruin?")
            Button("Back to the lobby") { model.backToLobby() }
                .buttonStyle(ChunkyButton())
                .at(20, stageHeight - 100, width: 350)
        }
    }
}

/// For someone without a hand: the public table and nothing else.
struct WatchingScreen: View {
    let table: PublicTable
    let place: Person.Place?
    let stageHeight: CGFloat

    var body: some View {
        TableScene(table: table, me: nil, shape: .low, showsPackets: table.phase == .build)
        switch place {
        case .nextRound:
            Message(
                title: "You’re in next round",
                text: "Pull up a stool and watch. You’ll get cards as soon as this round ends.")
        case .nextGame:
            Message(title: "You’re in next game", text: "This one is nearly over. Pull up a stool and watch.")
        case .seated, .tableFull, nil:
            Message(title: "Table’s full", text: "Enjoy the show.")
        }
        PromptSheet(prompt: table.prompt).at(110, 400, width: 170, alignment: .top)
    }
}
