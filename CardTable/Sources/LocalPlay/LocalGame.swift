import Foundation
import GameRules

/// One person against simulated players, all on one phone.
public struct LocalGame {
    public static let human: PlayerID = "you"
    private var engine: GameEngine
    private var simulated: [SimulatedPlayer]
    private var random: RandomSource
    private let clock: any GameClock
    /// Should stay empty. Tests check that simulated players only make legal moves.
    private(set) var rejectedMoves: [RuleViolation] = []

    public static let names = ["Marge", "Desmond", "Pru", "Lyle", "Odette", "Vern", "Bernice"]

    /// How many opponents this deck can deal to under these rules.
    public static func opponentRange(deck: Deck, rules: RuleSet = RuleSet()) -> ClosedRange<Int>? {
        let most = min(rules.players.upperBound, deck.seatsSupported(by: rules), names.count + 1)
        guard most >= rules.players.lowerBound else { return nil }
        return (rules.players.lowerBound - 1)...(most - 1)
    }

    public init(
        name: String = "You", opponents: Int, deck: Deck, rules: RuleSet = RuleSet(),
        clock: any GameClock, random: any RandomNumberGenerator
    ) throws {
        var random = RandomSource(random)
        let rivals = Self.names.prefix(opponents).map { Player(id: $0.lowercased(), name: $0) }
        engine = try GameEngine(
            players: [Player(id: Self.human, name: name)] + rivals, deck: deck, rules: rules,
            clock: clock, random: SeededRandom(seed: random.next()))
        simulated = rivals.map { SimulatedPlayer(id: $0.id) }
        self.random = random
        self.clock = clock
    }

    public var view: PlayerView {
        // The human is always seated, so this can't fail.
        try! engine.view(for: Self.human)
    }

    public var countdown: Countdown? { engine.countdown }

    /// Moves timers and simulated players on. Call several times a second.
    public mutating func step() {
        engine.advance()
        for index in simulated.indices {
            let id = simulated[index].id
            guard let view = try? engine.view(for: id) else { continue }
            for action in simulated[index].act(on: view, now: clock.now, random: &random) {
                do {
                    try engine.handle(action, from: id)
                } catch {
                    if let violation = error as? RuleViolation { rejectedMoves.append(violation) }
                }
            }
        }
    }

    public mutating func play(_ action: PlayerAction) throws {
        try engine.handle(action, from: Self.human)
    }

    public mutating func skipWait() throws { try engine.skipWait() }
}

/// Stops the game's time while the app is in the background, and can run it faster or slower.
public final class PausableClock: GameClock {
    private let base: any GameClock
    private let rate: Double
    private var skipped: TimeInterval = 0
    private var pausedAt: TimeInterval?

    /// A rate of 2 makes every timer run twice as fast.
    public init(base: any GameClock = SystemClock(), rate: Double = 1) {
        self.base = base
        self.rate = rate
    }

    public var now: TimeInterval { ((pausedAt ?? base.now) - skipped) * rate }

    public func pause() {
        if pausedAt == nil { pausedAt = base.now }
    }

    public func resume() {
        guard let pausedAt else { return }
        skipped += base.now - pausedAt
        self.pausedAt = nil
    }
}
