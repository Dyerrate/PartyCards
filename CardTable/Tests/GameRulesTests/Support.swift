import Foundation
@testable import GameRules

/// A game with a hand-cranked clock and a fixed seed.
struct Harness {
    var engine: GameEngine
    let clock: ManualClock

    static func deck(perType: Int = 40, prompts: Int = 12) -> Deck {
        Deck(
            prompts: (0..<prompts).map { Prompt(id: "p\($0)", text: "Prompt \($0)") },
            cards: CardType.allCases.flatMap { type in
                (0..<perType).map { Card(id: "\(type.rawValue)\($0)", type: type, text: "\(type.rawValue) \($0)") }
            })
    }

    static func players(_ count: Int) -> [Player] {
        (0..<count).map { Player(id: "P\($0)", name: "Player \($0)") }
    }

    init(players: Int = 4, seed: UInt64 = 1, rules: RuleSet = RuleSet(), deck: Deck = Harness.deck()) throws {
        clock = ManualClock(now: 1000)
        engine = try GameEngine(
            players: Self.players(players), deck: deck, rules: rules,
            clock: clock, random: SeededRandom(seed: seed))
    }

    var ids: [PlayerID] { engine.players.map(\.id) }
    var saboteur: PlayerID { engine.round.saboteur }
    var honest: [PlayerID] { ids.filter { $0 != saboteur } }

    func view(_ id: PlayerID) throws -> PlayerView { try engine.view(for: id) }

    mutating func wait(_ seconds: TimeInterval) {
        clock.advance(by: seconds)
        engine.advance()
    }

    mutating func timeOut() { wait(engine.timeRemaining ?? 0) }

    /// Lets timers run until the given phase.
    mutating func run(to phase: Phase) {
        while engine.phase != phase { timeOut() }
    }

    func answer(by id: PlayerID) -> AnswerID {
        engine.round.submissions.first { $0.author == id }!.id
    }

    mutating func vote(_ voter: PlayerID, funniest: PlayerID? = nil, saboteur: PlayerID? = nil) throws {
        if let funniest { try engine.handle(.voteFunniest(answer(by: funniest)), from: voter) }
        if let saboteur { try engine.handle(.voteSaboteur(answer(by: saboteur)), from: voter) }
    }
}
