import Foundation
import Testing
@testable import GameRules

@Suite struct TimingAndSecrecyTests {
    @Test func phasesLastAsLongAsTheRulesSay() throws {
        var game = try Harness()
        let expected: [(Phase, TimeInterval)] = [
            (.role, 10), (.prompt, 10), (.build, 30), (.reveal, 17.4), (.vote, 15), (.unmask, 15), (.role, 10),
        ]
        for (phase, seconds) in expected {
            #expect(game.engine.phase == phase)
            #expect(abs((game.engine.timeRemaining ?? 0) - seconds) < 0.001)
            game.wait(seconds - 0.5)
            #expect(game.engine.phase == phase)
            game.wait(0.5)
        }
        #expect(game.engine.round.number == 2)
    }

    @Test func aLongGapMovesOnlyOnePhase() throws {
        var game = try Harness()
        game.wait(500)
        #expect(game.engine.phase == .prompt)
        #expect(game.engine.timeRemaining == 10)
    }

    @Test func gameEndsAfterSixRounds() throws {
        var game = try Harness()
        game.run(to: .finished)
        #expect(game.engine.round.number == 6)
        #expect(game.engine.timeRemaining == nil)
        game.wait(100)
        #expect(game.engine.phase == .finished)
    }

    @Test func roleScreenEndsWhenEveryoneIsReady() throws {
        var game = try Harness()
        for id in game.ids {
            #expect(game.engine.phase == .role)
            try game.engine.handle(.ready, from: id)
        }
        #expect(game.engine.phase == .prompt)
        #expect(throws: RuleViolation.wrongPhase) { try game.engine.handle(.ready, from: "P0") }
    }

    @Test(arguments: 4...8) func revealGivesEachAnswerFourSeconds(players: Int) throws {
        var game = try Harness(players: players)
        game.run(to: .reveal)
        #expect(try game.view("P0").answers.isEmpty)
        #expect(game.engine.countdown == Countdown(remaining: 4, total: 4))
        game.wait(1.4)
        for shown in 1...players {
            #expect(game.engine.phase == .reveal)
            #expect(try game.view("P0").answers.map(\.id) == Array(0..<shown))
            #expect(abs((game.engine.countdown?.remaining ?? 0) - 4) < 0.001)
            game.wait(4)
        }
        #expect(game.engine.phase == .vote)
        #expect(game.engine.countdown == Countdown(remaining: 15, total: 15))
    }

    @Test func actionsAreRejectedInTheWrongPhase() throws {
        var game = try Harness()
        let card = try game.view("P0").hand[0]
        #expect(throws: RuleViolation.wrongPhase) { try game.engine.handle(.place(cardID: card.id), from: "P0") }
        #expect(throws: RuleViolation.wrongPhase) { try game.engine.handle(.voteFunniest(0), from: "P0") }
        game.run(to: .build)
        #expect(throws: RuleViolation.wrongPhase) { try game.engine.skipWait() }
    }

    @Test func onlyTheSaboteurLearnsTheRoleBeforeTheUnmask() throws {
        var game = try Harness()
        for phase in [Phase.role, .prompt, .build, .reveal, .vote] {
            game.run(to: phase)
            for id in game.ids {
                let view = try game.view(id)
                #expect(view.isSaboteur == (id == game.saboteur))
                #expect(view.result == nil)
                #expect(view.markedCard == game.engine.round.markedCards[id])
            }
        }
        game.timeOut()
        #expect(try game.view(game.honest[0]).result?.saboteur == game.saboteur)
    }

    /// Checks the encoded view, which is what would go over a connection.
    @Test func viewsNeverContainAnotherPlayersCards() throws {
        var game = try Harness()
        game.run(to: .build)
        let placed = try game.view("P1").hand[0]
        try game.engine.handle(.place(cardID: placed.id), from: "P1")
        let json = String(decoding: try JSONEncoder().encode(game.view("P0")), as: UTF8.self)
        #expect(!json.contains("\"\(placed.id)\""))
        for card in try game.view("P1").hand { #expect(!json.contains("\"\(card.id)\"")) }
    }

    /// Someone who is only watching gets the public table, which must hold no secrets.
    @Test func publicTableHoldsNoSecretsBeforeTheUnmask() throws {
        var game = try Harness()
        game.run(to: .build)
        let placed = try game.view("P1").hand[0]
        try game.engine.handle(.place(cardID: placed.id), from: "P1")
        let json = String(decoding: try JSONEncoder().encode(game.engine.publicTable), as: UTF8.self)
        for card in Harness.deck().cards { #expect(!json.contains("\"\(card.id)\"")) }
        game.run(to: .vote)
        #expect(game.engine.publicTable.result == nil)
    }

    /// Answers are numbered in shuffled order, so a number can't be matched to a seat.
    @Test func answerOrderDoesNotFollowSeatOrder() throws {
        let orders = try (0..<20).map { seed in
            var game = try Harness(seed: UInt64(seed))
            game.run(to: .reveal)
            return game.engine.round.submissions.map(\.author)
        }
        #expect(Set(orders).count > 5)
    }

    @Test func viewsAndActionsSurviveEncoding() throws {
        var game = try Harness()
        game.run(to: .unmask)
        let view = try game.view("P0")
        #expect(try JSONDecoder().decode(PlayerView.self, from: JSONEncoder().encode(view)) == view)
        let action = PlayerAction.place(cardID: "x")
        #expect(try JSONDecoder().decode(PlayerAction.self, from: JSONEncoder().encode(action)) == action)
    }
}
