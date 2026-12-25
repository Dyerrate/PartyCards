import Foundation
import GameRules
import Testing
@testable import LocalPlay

/// The app's deck files, found relative to this source file.
private func deck(_ name: String) throws -> Deck {
    try Deck.load(from: URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "App/Resources/\(name).json"))
}

@Suite struct LocalPlayTests {
    /// The 50-card paper deck caps the table at 7; the placeholder deck covers all 8 seats.
    @Test(arguments: [("deck", 3...6), ("placeholder-deck", 3...7)])
    func appDecksFollowTheWritingRules(name: String, opponents: ClosedRange<Int>) throws {
        let deck = try deck(name)
        #expect(deck.problems() == [])
        #expect(LocalGame.opponentRange(deck: deck) == opponents)
        #expect(deck.prompts.count >= RuleSet().rounds)
    }

    /// Six rounds at every table size, with the human playing in some games and idle in others.
    @Test(arguments: 3...7) func fullGamesFinish(opponents: Int) throws {
        let deck = try deck("placeholder-deck")
        for seed in 0..<20 {
            let clock = ManualClock()
            var game = try LocalGame(
                opponents: opponents, deck: deck, clock: clock, random: SeededRandom(seed: UInt64(seed)))
            var steps = 0
            while game.view.phase != .finished, steps < 10_000 {
                clock.advance(by: 0.1)
                game.step()
                if seed.isMultiple(of: 2) { try takeTurn(in: &game) }
                steps += 1
            }
            #expect(game.view.phase == .finished)
            #expect(game.view.round == 6)
            #expect(!game.view.winners.isEmpty)
            #expect(game.rejectedMoves == [])
        }
    }

    private func takeTurn(in game: inout LocalGame) throws {
        let view = game.view
        if view.phase == .build, !view.isLockedIn {
            try game.play(.place(cardID: (view.requiredCard ?? view.hand[0]).id))
            try game.play(.lockIn)
        } else if view.phase == .vote, view.mySaboteurVote == nil {
            let pick = view.answers.first { $0.id != view.myAnswer }!.id
            try game.play(.voteFunniest(pick))
            try game.play(.voteSaboteur(pick))
        }
    }

    @Test func clockRateScalesTime() {
        let base = ManualClock(now: 10)
        let clock = PausableClock(base: base, rate: 4)
        let start = clock.now
        base.advance(by: 3)
        #expect(clock.now - start == 12)
    }

    @Test func pausingStopsTime() {
        let base = ManualClock(now: 100)
        let clock = PausableClock(base: base)
        base.advance(by: 5)
        clock.pause()
        base.advance(by: 60)
        clock.pause()
        #expect(clock.now == 105)
        clock.resume()
        base.advance(by: 2)
        #expect(clock.now == 107)
    }
}
