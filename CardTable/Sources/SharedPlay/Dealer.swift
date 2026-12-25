import Foundation
import GameRules

/// Waiting times for phones that drop out.
public struct PatienceRules: Sendable {
    /// Silence before a phone counts as dropped.
    public var silence: TimeInterval = 3
    /// How long the game waits for a dropped player, or for the dealer.
    public var wait: TimeInterval = 15
    /// How long “Misdeal! Again!” stays up.
    public var misdeal: TimeInterval = 2.5

    public init() {}
}

/// The part that runs only on the dealer's phone. It holds every secret.
final class Dealer {
    let term: Int
    private let me: PlayerID
    private let deck: Deck
    private let rules: RuleSet
    private let patience: PatienceRules
    private let faces: [String]
    private var random: RandomSource

    private var profiles: [PlayerID: Profile]
    /// Everyone in order of arrival. Decides seats in the lobby.
    private var order: [PlayerID]
    private var givenFaces: [PlayerID: String]

    /// Counts only while this phone is awake, so other players don't time out while it sleeps.
    private var time: TimeInterval = 0
    private var lastSeen: [PlayerID: TimeInterval] = [:]
    private var droppedAt: [PlayerID: TimeInterval] = [:]

    private let gameClock = ManualClock()
    private(set) var engine: GameEngine?
    private var misdealLeft: TimeInterval = 0
    private var isShort = false

    private var capacity: Int { min(rules.players.upperBound, deck.seatsSupported(by: rules)) }

    init(
        term: Int, me: Profile, deck: Deck, rules: RuleSet, patience: PatienceRules, faces: [String],
        random: any RandomNumberGenerator, inherited: Inheritance? = nil
    ) {
        self.term = term
        self.me = me.id
        self.deck = deck
        self.rules = rules
        self.patience = patience
        self.faces = faces
        self.random = RandomSource(random)
        profiles = [me.id: me]
        order = [me.id]
        givenFaces = [:]
        if let inherited { takeOver(inherited) }
        greet(me)
    }

    // MARK: People

    func greet(_ profile: Profile) {
        lastSeen[profile.id] = time
        droppedAt[profile.id] = nil
        if !order.contains(profile.id) { order.append(profile.id) }
        if profiles[profile.id] != profile || givenFaces[profile.id] == nil {
            profiles[profile.id] = profile
            chooseFace(for: profile.id, wanted: profile.face)
        }
        if let engine, !engine.players.contains(where: { $0.id == profile.id }), place(of: profile.id) == .nextRound {
            self.engine?.seatNextRound(player(profile.id))
        }
    }

    /// The phone left the session, so there is no need to wait for silence.
    func lost(_ id: PlayerID) {
        if droppedAt[id] == nil { droppedAt[id] = time }
    }

    private func chooseFace(for id: PlayerID, wanted: String?) {
        let taken = Set(givenFaces.filter { $0.key != id }.values)
        if let wanted, faces.contains(wanted), !taken.contains(wanted) {
            givenFaces[id] = wanted
        } else if givenFaces[id] == nil {
            givenFaces[id] = faces.first { !taken.contains($0) } ?? faces[0]
        }
    }

    private func player(_ id: PlayerID) -> Player {
        Player(id: id, name: String((profiles[id]?.name ?? "").prefix(Profile.longestName)))
    }

    private func presence(of id: PlayerID) -> Person.Presence {
        guard let dropped = droppedAt[id] else { return .here }
        return time - dropped >= patience.wait ? .gone : .backSoon
    }

    /// Where someone is, given that the first ones to arrive get the seats.
    private func place(of id: PlayerID) -> Person.Place {
        guard let engine else {
            return (order.firstIndex(of: id) ?? 0) < capacity ? .seated : .tableFull
        }
        if engine.players.contains(where: { $0.id == id }) { return .seated }
        let waiting = order.filter { other in !engine.players.contains { $0.id == other } }
        let isRoom = engine.players.count + (waiting.firstIndex(of: id) ?? 0) < capacity
        guard isRoom else { return .tableFull }
        let table = engine.publicTable
        return table.round < table.rounds ? .nextRound : .nextGame
    }

    private var people: [Person] {
        let seated = engine?.players.map(\.id) ?? Array(order.prefix(capacity))
        let watching = order.filter { !seated.contains($0) && droppedAt[$0] == nil }
        return (seated + watching).map { id in
            Person(
                id: id, name: profiles[id]?.name ?? "", face: givenFaces[id] ?? faces[0],
                presence: presence(of: id), place: place(of: id))
        }
    }

    // MARK: Lobby

    /// Frees the chairs of people who have left the lobby.
    private func clearChairs() {
        for id in order where droppedAt[id] != nil {
            order.removeAll { $0 == id }
            profiles[id] = nil
            givenFaces[id] = nil
            lastSeen[id] = nil
            droppedAt[id] = nil
        }
    }

    private var canStart: Bool {
        engine == nil && min(order.count, capacity) >= rules.players.lowerBound
    }

    // MARK: Requests

    func handle(_ request: TableMessage.Request, from id: PlayerID) {
        switch request {
        case .act(let action):
            // A refusal means time ran out mid-tap. The next snapshot puts that phone right.
            guard isRunning else { return }
            try? engine?.handle(action, from: id)
        case .start:
            guard canStart else { return }
            let players = order.prefix(capacity).map(player)
            engine = try? GameEngine(
                players: players, deck: deck, rules: rules, clock: gameClock,
                random: SeededRandom(seed: random.next()))
        case .backToLobby:
            guard let engine, engine.phase == .finished || isShort else { return }
            self.engine = nil
            misdealLeft = 0
            isShort = false
            clearChairs()
        }
    }

    // MARK: Time

    private var isRunning: Bool { engine != nil && misdealLeft <= 0 && !isShort }

    func step(by seconds: TimeInterval) {
        time += seconds
        lastSeen[me] = time
        for id in order {
            if droppedAt[id] == nil, time - lastSeen[id, default: time] > patience.silence {
                droppedAt[id] = lastSeen[id]
            }
        }
        guard engine != nil else { return clearChairs() }

        engine!.absent = Set(order.filter { presence(of: $0) == .gone })
        // Too few people comes first: the round waits as it is, in case they come back.
        isShort = isTooEmpty
        guard !isShort else { return }
        if misdealLeft > 0 {
            misdealLeft -= seconds
            return
        }
        if engine!.needsRedeal {
            engine!.dealAgain()
            misdealLeft = patience.misdeal
            return
        }
        gameClock.advance(by: seconds)
        engine!.advance()
    }

    private var isTooEmpty: Bool {
        guard let engine, engine.phase != .finished else { return false }
        return engine.players.count { presence(of: $0.id) != .gone } < rules.players.lowerBound
    }

    // MARK: Snapshots

    /// Everything this one person may see. Only their own cards are ever in it.
    func snapshot(for id: PlayerID) -> Snapshot {
        let hand = try? engine?.view(for: id)
        return Snapshot(
            term: term, people: people, host: me, capacity: capacity, canStart: canStart,
            table: engine?.publicTable, hand: hand,
            notice: engine == nil ? nil : (isShort ? .needPlayers : (misdealLeft > 0 ? .misdeal : nil)),
            isRunning: isRunning, countdown: engine?.countdown)
    }

    // MARK: Taking over

    /// What a phone knows when the dealer vanishes. All of it was public.
    struct Inheritance {
        let snapshot: Snapshot
        let lostDealer: PlayerID?
        let bestAnswer: BestAnswer?
        let usedPrompts: Set<Prompt>
        /// The people this phone has heard from recently.
        let alive: Set<PlayerID>
    }

    private func takeOver(_ old: Inheritance) {
        order = old.snapshot.people.map(\.id)
        for person in old.snapshot.people {
            profiles[person.id] = profiles[person.id]
                ?? Profile(id: person.id, name: person.name, face: person.face)
            givenFaces[person.id] = person.face
            if person.id == me || old.alive.contains(person.id) {
                lastSeen[person.id] = time
            } else {
                // The dealer has already been waited for. Anyone else gets the usual time.
                let wasGone = person.id == old.lostDealer || person.presence == .gone
                droppedAt[person.id] = time - (wasGone ? patience.wait : 0)
            }
        }
        guard let table = old.snapshot.table else { return clearChairs() }

        let seats = table.seats.map(\.player)
        let gone = Set(seats.map(\.id).filter { presence(of: $0) == .gone })
        let roundIsOver = table.phase == .unmask || table.phase == .finished
        let gameIsOver = roundIsOver && table.round == table.rounds
        let saved = SavedGame(
            scores: Dictionary(uniqueKeysWithValues: table.seats.map { ($0.id, $0.score) }),
            nextRound: roundIsOver && !gameIsOver ? table.round + 1 : table.round,
            usedPrompts: old.usedPrompts, bestAnswer: old.bestAnswer, absent: gone,
            finishedTable: gameIsOver ? table : nil)
        engine = try? GameEngine(
            players: seats, deck: deck, rules: rules, clock: gameClock,
            random: SeededRandom(seed: random.next()), resuming: saved)
        if !roundIsOver { misdealLeft = patience.misdeal }
        isShort = isTooEmpty
    }
}
