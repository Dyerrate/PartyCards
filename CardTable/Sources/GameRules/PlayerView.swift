import Foundation

public typealias PlayerID = String
public typealias AnswerID = Int

public struct Player: Codable, Hashable, Identifiable, Sendable {
    public let id: PlayerID
    public let name: String

    public init(id: PlayerID, name: String) {
        self.id = id
        self.name = name
    }
}

public enum Phase: String, Codable, CaseIterable, Sendable {
    case role, prompt, build, reveal, vote, unmask, finished
}

/// Everything a player can ask the host to do.
public enum PlayerAction: Codable, Hashable, Sendable {
    /// Done with the role screen.
    case ready
    case place(cardID: String)
    case takeBack(cardID: String)
    case lockIn
    case voteFunniest(AnswerID)
    case voteSaboteur(AnswerID)
}

public enum RuleViolation: Error, Equatable, Sendable {
    case unknownPlayer
    case wrongPhase
    case cardNotInHand
    case cardNotOnTable
    case tooManyCards
    case notEnoughCards
    case mustPlayPlantedCard
    case alreadyLockedIn
    case noSuchAnswer
    case cannotPickOwnAnswer
}

public enum SetupError: Error, Equatable, Sendable {
    case playerCount(allowed: ClosedRange<Int>)
    case duplicatePlayers
    case noPrompts
    case unknownForcedSaboteur
    case notEnoughCards(CardType)
}

/// An answer on the table. The number says nothing about who wrote it.
public struct Answer: Codable, Hashable, Identifiable, Sendable {
    public let id: AnswerID
    public let cards: [Card]
}

public struct PointsEarned: Codable, Hashable, Sendable {
    public var funny = 0
    public var spotting = 0
    public var escaping = 0
    public var total: Int { funny + spotting + escaping }

    public init(funny: Int = 0, spotting: Int = 0, escaping: Int = 0) {
        self.funny = funny
        self.spotting = spotting
        self.escaping = escaping
    }
}

/// The answer with the most “funniest” votes in the whole game.
public struct BestAnswer: Codable, Hashable, Sendable {
    public let prompt: Prompt
    public let cards: [Card]
    public let author: PlayerID
    /// Kept here because the author may have left the table by the end.
    public let authorName: String
    public let votes: Int

    public init(prompt: Prompt, cards: [Card], author: PlayerID, authorName: String, votes: Int) {
        self.prompt = prompt
        self.cards = cards
        self.author = author
        self.authorName = authorName
        self.votes = votes
    }
}

/// What everyone learns at the unmask.
public struct RoundResult: Codable, Hashable, Sendable {
    public let round: Int
    public let saboteur: PlayerID
    public let plantedCard: Card
    public let saboteurEscaped: Bool
    /// The players who picked the saboteur, leaving out the saboteur's own decoy.
    public let spottedBy: [PlayerID]
    public let authors: [AnswerID: PlayerID]
    public let funnyVotes: [AnswerID: Int]
    public let points: [PlayerID: PointsEarned]
}

/// What everyone may see. Someone who is only watching gets this and nothing else.
public struct PublicTable: Codable, Hashable, Sendable {
    public struct Seat: Codable, Hashable, Identifiable, Sendable {
        public let player: Player
        public let score: Int
        /// Done with the role screen, locked in while building, or both votes cast while voting.
        /// How many cards a player has put down is left out on purpose: it would give away
        /// which answer is theirs.
        public let isReady: Bool
        public var id: PlayerID { player.id }
    }

    public let phase: Phase
    public let round: Int
    public let rounds: Int
    public let pointsMultiplier: Int
    public let prompt: Prompt
    public let seats: [Seat]
    /// The answers flipped so far.
    public let answers: [Answer]
    public let answerCount: Int
    /// Set during the unmask and after the game.
    public let result: RoundResult?
    /// Set once the game is over. More than one player means a shared win.
    public let winners: [PlayerID]
    /// Set once the game is over, unless nobody got a single vote. The earliest wins a tie.
    public let bestAnswer: BestAnswer?
}

/// What a new dealer needs to carry on a game after the old dealer's phone is lost. All of it
/// was public, so no secrets change hands.
public struct SavedGame: Sendable {
    public var scores: [PlayerID: Int]
    public var nextRound: Int
    public var usedPrompts: Set<Prompt>
    public var bestAnswer: BestAnswer?
    public var absent: Set<PlayerID>
    /// The last table, if the game was already over.
    public var finishedTable: PublicTable?

    public init(
        scores: [PlayerID: Int], nextRound: Int, usedPrompts: Set<Prompt> = [],
        bestAnswer: BestAnswer? = nil, absent: Set<PlayerID> = [], finishedTable: PublicTable? = nil
    ) {
        self.scores = scores
        self.nextRound = nextRound
        self.usedPrompts = usedPrompts
        self.bestAnswer = bestAnswer
        self.absent = absent
        self.finishedTable = finishedTable
    }
}

/// What one player is allowed to know: the public table and their own secrets.
/// Everything else stays with the dealer, inside `GameEngine`.
@dynamicMemberLookup
public struct PlayerView: Codable, Hashable, Sendable {
    public typealias Seat = PublicTable.Seat

    public let table: PublicTable
    public let me: PlayerID
    public let hand: [Card]
    public let onTable: [Card]
    public let isLockedIn: Bool
    public let isSaboteur: Bool
    /// Everyone has one marked card. It is planted for the saboteur and harmless otherwise.
    public let markedCard: Card
    public let myAnswer: AnswerID?
    public let myFunniestVote: AnswerID?
    public let mySaboteurVote: AnswerID?

    /// The card this player has to include in their answer, if any.
    public var requiredCard: Card? { isSaboteur ? markedCard : nil }

    /// Reads public facts straight from the table, for example `view.phase`.
    public subscript<Value>(dynamicMember path: KeyPath<PublicTable, Value>) -> Value {
        table[keyPath: path]
    }
}
