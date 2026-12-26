import Foundation
import GameRules
import Testing
@testable import StandIns

/// The app's deck, found relative to this source file.
private func appDeck() throws -> Deck {
    try Deck.load(from: URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "App/Resources/deck.json"))
}

@Suite struct StandInTests {
    @Test func theAppsDeckFollowsTheWritingRulesAndSeatsEight() throws {
        let deck = try appDeck()
        #expect(deck.problems() == [])
        #expect(deck.seatsSupported(by: RuleSet()) >= 8)
        #expect(deck.prompts.count >= RuleSet().rounds)
    }

    /// Six rounds at every table size, with everyone playing in some games and one player idle in
    /// others.
    @Test(arguments: 2...8) func fullGamesFinish(players: Int) throws {
        let deck = try appDeck()
        for seed in 0..<20 {
            var game = try Play(players: players, deck: deck, seed: UInt64(seed), idle: seed.isMultiple(of: 2) ? 0 : 1)
            game.playToTheEnd()
            #expect(game.engine.phase == .finished)
            #expect(game.engine.publicTable.round == 6)
            #expect(!game.engine.publicTable.winners.isEmpty)
            #expect(game.rejectedMoves == [])
        }
    }

    /// With two, both votes can only go to the other's answer, so the saboteur is always caught.
    /// The other player gets 200 points and the saboteur 100, double in the last round.
    @Test func twoPlayersAlwaysCatchEachOther() throws {
        var game = try Play(players: 2, deck: try appDeck(), seed: 3)
        game.playToTheEnd { table in
            guard table.phase == .unmask, let result = table.result else { return }
            let double = table.round == 6 ? 2 : 1
            #expect(!result.saboteurEscaped)
            for seat in table.seats {
                #expect(result.points[seat.id]?.total == (seat.id == result.saboteur ? 100 : 200) * double)
            }
        }
        #expect(game.engine.publicTable.seats.map(\.score).reduce(0, +) == 2100)
    }

    /// Prints whole games, to check by hand against the rules.
    @Test(arguments: [2, 8]) func transcript(players: Int) throws {
        var game = try Play(players: players, deck: try appDeck(), seed: 42), journal = Journal()
        var lines = ["=== \(players) players ==="]
        game.playToTheEnd { [clock = game.clock] in lines += journal.note($0, at: clock.now) }
        lines.append("=== end ===")
        print(lines.joined(separator: "\n"))
        #expect(lines.count > 60)
    }
}

/// A whole game between simulated players.
private struct Play {
    let clock = ManualClock()
    var engine: GameEngine
    var actors: [SimulatedPlayer]
    var random: RandomSource
    /// Should stay empty.
    var rejectedMoves: [RuleViolation] = []

    init(players: Int, deck: Deck, seed: UInt64, idle: Int = 0) throws {
        let people = ["Sam", "Priya", "Marcus", "Dee", "Jonah", "Alex", "Kit", "Noor"].prefix(players)
            .map { Player(id: $0.lowercased(), name: $0) }
        engine = try GameEngine(players: people, deck: deck, clock: clock, random: SeededRandom(seed: seed))
        actors = people.dropFirst(idle).map { SimulatedPlayer(id: $0.id) }
        random = RandomSource(SeededRandom(seed: seed + 100))
    }

    mutating func playToTheEnd(watching: (PublicTable) -> Void = { _ in }) {
        var last: Phase?
        for _ in 0..<10_000 where engine.phase != .finished || last != .finished {
            if engine.phase != last { watching(engine.publicTable) }
            last = engine.phase
            clock.advance(by: 0.1)
            engine.advance()
            for index in actors.indices {
                let id = actors[index].id
                guard let view = try? engine.view(for: id) else { continue }
                for action in actors[index].act(on: view, now: clock.now, random: &random) {
                    do { try engine.handle(action, from: id) } catch {
                        if let violation = error as? RuleViolation { rejectedMoves.append(violation) }
                    }
                }
            }
        }
    }
}
