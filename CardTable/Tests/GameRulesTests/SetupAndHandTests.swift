import Foundation
import Testing
@testable import GameRules

@Suite struct SetupAndHandTests {
    @Test(arguments: 2...8) func dealsTheRightHand(players: Int) throws {
        let game = try Harness(players: players)
        var dealt: [Card] = []
        for id in game.ids {
            let hand = try game.view(id).hand
            dealt += hand
            let counts = Dictionary(grouping: hand, by: \.type).mapValues(\.count)
            #expect(counts == [.person: 2, .thing: 2, .action: 2, .twist: 1])
        }
        #expect(Set(dealt).count == players * 7)
    }

    @Test(arguments: [1, 9]) func rejectsOtherPlayerCounts(players: Int) {
        #expect(throws: SetupError.playerCount(allowed: 2...8)) { try Harness(players: players) }
    }

    @Test func rejectsADeckThatCannotFillEveryHand() {
        #expect(throws: SetupError.notEnoughCards(.person)) {
            try Harness(players: 8, deck: Harness.deck(perType: 15))
        }
    }

    @Test func sameSeedGivesTheSameGame() throws {
        var a = try Harness(seed: 7), b = try Harness(seed: 7), c = try Harness(seed: 8)
        a.run(to: .finished); b.run(to: .finished); c.run(to: .finished)
        #expect(try a.view("P0") == b.view("P0"))
        #expect(try a.view("P0") != c.view("P0"))
    }

    @Test func refillReplacesPlayedCardsWithTheSameTypes() throws {
        var game = try Harness()
        game.run(to: .build)
        let id = game.honest[0]
        let before = try game.view(id).hand
        let played = [before.first { $0.type == .action }!, before.first { $0.type == .twist }!]
        for card in played { try game.engine.handle(.place(cardID: card.id), from: id) }
        try game.engine.handle(.lockIn, from: id)
        #expect(try game.view(id).hand.count == 5)

        game.run(to: .unmask)
        let after = try game.view(id).hand
        #expect(Set(before).subtracting(played).isSubset(of: after))
        let counts = Dictionary(grouping: after, by: \.type).mapValues(\.count)
        #expect(counts == [.person: 2, .thing: 2, .action: 2, .twist: 1])
    }

    /// The smallest legal deck forces a reshuffle of played cards every round.
    @Test func reshufflesPlayedCardsWhenATypeRunsOut() throws {
        var game = try Harness(players: 8, deck: Harness.deck(perType: 16))
        while game.engine.phase != .finished {
            game.timeOut()
            guard game.engine.phase == .unmask else { continue }
            let held = game.engine.hands.values.flatMap { $0 }
            #expect(held.count == 56)
            #expect(Set(held).count == 56)
        }
    }

    @Test func promptsDoNotRepeatUntilTheyRunOut() throws {
        var game = try Harness(deck: Harness.deck(prompts: 6))
        var seen: [String] = []
        while game.engine.phase != .finished {
            if game.engine.phase == .role { seen.append(game.engine.round.prompt.id) }
            game.timeOut()
        }
        #expect(seen.count == 6)
        #expect(Set(seen).count == 6)
    }

    @Test func survivesFewerPromptsThanRounds() throws {
        var game = try Harness(deck: Harness.deck(prompts: 2))
        game.run(to: .finished)
        #expect(game.engine.round.number == 6)
    }
}
