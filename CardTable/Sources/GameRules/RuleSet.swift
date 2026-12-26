import Foundation

/// Every number and switch in the game, so a rule change is a one-line edit here.
public struct RuleSet: Equatable, Sendable {
    public var players = 2...8
    public var rounds = 6
    public var hand: [CardType: Int] = [.person: 2, .thing: 2, .action: 2, .twist: 1]
    public var cardsPerAnswer = 1...3

    // Seconds.
    /// The longest the role screen stays up. It ends sooner once everyone is ready.
    public var roleTime: TimeInterval = 10
    public var promptTime: TimeInterval = 10
    public var buildTime: TimeInterval = 30
    /// The answers are gathered and shuffled on the table before the first one opens.
    public var gatherTime: TimeInterval = 1.4
    public var revealTimePerAnswer: TimeInterval = 4
    /// Covers both picks: funniest, then saboteur.
    public var voteTime: TimeInterval = 15
    public var unmaskTime: TimeInterval = 15

    public var pointsPerFunnyVote = 100
    public var pointsForSpotting = 100
    public var pointsForEscaping = 200
    public var finalRoundMultiplier = 2

    // Working defaults that the product owner has not confirmed yet.
    /// The same player can be the saboteur twice running.
    public var saboteurMayRepeat = true
    /// What happens to cards already on the table when the build timer runs out. When true they
    /// are played; when false they go back to the hand and one random card is played.
    public var timeoutPlaysCardsOnTable = true
    /// The saboteur escapes when fewer than this share of the other players pick them.
    public var catchShare = 0.5

    /// For testing: this player is the saboteur in every round.
    public var forcedSaboteur: PlayerID?

    public init() {}

    public func multiplier(forRound round: Int) -> Int {
        round == rounds ? finalRoundMultiplier : 1
    }

    /// Skipped votes count as not catching the saboteur.
    public func saboteurEscapes(caughtBy catchers: Int, playerCount: Int) -> Bool {
        Double(catchers) < Double(playerCount - 1) * catchShare
    }

    func duration(of phase: Phase, playerCount: Int) -> TimeInterval? {
        switch phase {
        case .role: roleTime
        case .prompt: promptTime
        case .build: buildTime
        case .reveal: gatherTime + revealTimePerAnswer * Double(playerCount)
        case .vote: voteTime
        case .unmask: unmaskTime
        case .finished: nil
        }
    }
}
