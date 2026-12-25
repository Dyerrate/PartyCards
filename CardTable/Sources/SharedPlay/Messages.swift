import Foundation
import GameRules

/// Who someone is, chosen on their own phone and kept between games.
public struct Profile: Codable, Hashable, Sendable {
    public static let longestName = 10

    /// Made once per phone. It is how a player gets their seat back after dropping out.
    public let id: PlayerID
    public let name: String
    /// The face they would like. The dealer gives them another if it is taken.
    public let face: String?

    public init(id: PlayerID, name: String, face: String?) {
        self.id = id
        self.name = String(name.prefix(Self.longestName))
        self.face = face
    }

    init(botID: PlayerID, name: String, face: String) {
        id = botID
        self.name = name
        self.face = face
    }
}

/// Someone in the lobby or the game, as everyone sees them.
public struct Person: Codable, Hashable, Identifiable, Sendable {
    public enum Presence: String, Codable, Sendable {
        case here
        /// Lost contact a moment ago.
        case backSoon
        /// Lost contact for longer than the game waits.
        case gone
    }

    public enum Place: String, Codable, Sendable {
        case seated
        /// Watching for now.
        case nextRound, nextGame
        case tableFull
    }

    public let id: PlayerID
    public let name: String
    public let face: String
    public let isSimulated: Bool
    public let presence: Presence
    public let place: Place

    public init(id: PlayerID, name: String, face: String, isSimulated: Bool, presence: Presence, place: Place) {
        self.id = id
        self.name = name
        self.face = face
        self.isSimulated = isSimulated
        self.presence = presence
        self.place = place
    }
}

public enum Notice: String, Codable, Sendable {
    /// The round is being dealt again. The reason is never given.
    case misdeal
    /// Too few players are left.
    case needPlayers
}

/// What phones send each other.
public enum TableMessage: Codable, Sendable {
    /// Sent every second to everyone, so each phone knows who is still there.
    case hello(Hello)
    /// From the dealer to one phone: everything that phone may show.
    case snapshot(Snapshot)
    /// To the dealer.
    case request(Request)

    public struct Hello: Codable, Sendable {
        public let profile: Profile
        /// The term of the last snapshot this phone holds. Only those phones can take over.
        public let term: Int
    }

    public enum Request: Codable, Sendable {
        case act(PlayerAction)
        case start
        /// Simulated players bring the table up to this many. They leave as people join.
        case fillSeats(upTo: Int)
        case backToLobby
    }
}

public struct Snapshot: Codable, Equatable, Sendable {
    /// Goes up by one each time another phone takes over dealing.
    public let term: Int
    public var sequence = 0
    public let people: [Person]
    /// The player whose phone deals.
    public let host: PlayerID
    public let filledSeats: Int
    /// The most who can play with this deck.
    public let capacity: Int
    public let canStart: Bool
    /// Nil in the lobby.
    public let table: PublicTable?
    /// Nil for anyone who is only watching.
    public let hand: PlayerView?
    public let notice: Notice?
    /// Whether time is moving.
    public let isRunning: Bool
    public var countdown: Countdown?

    /// The timer changes all the time and phones count down by themselves, so it alone is no
    /// reason to send a new snapshot. A jump is.
    func isWorthSending(after last: Snapshot) -> Bool {
        var copy = self
        copy.sequence = last.sequence
        if let old = last.countdown, let new = countdown, old.total == new.total,
           new.remaining <= old.remaining {
            copy.countdown = last.countdown
        }
        return copy != last
    }
}
