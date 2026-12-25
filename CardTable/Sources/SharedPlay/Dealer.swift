import Foundation
import GameRules
import LocalPlay

/// Waiting times for phones that drop out.
public struct PatienceRules: Sendable {
    /// Silence before a phone counts as dropped.
    public var silence: TimeInterval = 3
    /// How long the game waits for a dropped player, or for the dealer.
    public var wait: TimeInterval = 15
    /// How long “Misdeal! Again!” stays up.
    public var misdeal: TimeInterval = 2.5
    /// With “Fill empty seats” on, simulated players bring the table up to this many. Five
    /// rather than four, so one phone can drop out without stopping the game.
    public var filledSeats = 5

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
    private var bots: Set<PlayerID> = []

    /// Counts only while this phone is awake, so other players don't time out while it sleeps.
    private var time: TimeInterval = 0
    private var lastSeen: [PlayerID: TimeInterval] = [:]
    private var droppedAt: [PlayerID: TimeInterval] = [:]

    private let gameClock = ManualClock()
    private(set) var engine: GameEngine?
    private var simulated: [SimulatedPlayer] = []
    private var misdealLeft: TimeInterval = 0
    private var isShort = false
    private var fillsEmptySeats: Bool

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
        fillsEmptySeats = false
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
            // A friend takes a bot's seat if there is one.
            let bot = engine.players.map(\.id).last { bots.contains($0) && !engine.seatsToBeReplaced.contains($0) }
            self.engine?.seatNextRound(player(profile.id), replacing: bot)
        }
    }

    /// The phone left the session, so there is no need to wait for silence.
    func lost(_ id: PlayerID) {
        if droppedAt[id] == nil { droppedAt[id] = time }
    }

    private func chooseFace(for id: PlayerID, wanted: String?) {
        // In the lobby a bot gives way to a person who wants its face.
        if engine == nil, let bot = bots.first(where: { givenFaces[$0] == wanted }) { forget(bot) }
        let taken = Set(givenFaces.filter { $0.key != id }.values)
        if let wanted, faces.contains(wanted), !taken.contains(wanted) {
            givenFaces[id] = wanted
        } else if givenFaces[id] == nil {
            givenFaces[id] = faces.first { !taken.contains($0) } ?? faces[0]
        }
    }

    private func player(_ id: PlayerID) -> Player {
        let name = profiles[id]?.name ?? ""
        return Player(id: id, name: bots.contains(id) ? name : String(name.prefix(Profile.longestName)))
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
        let friends = engine.players.count { !bots.contains($0.id) }
        let isRoom = friends + (waiting.firstIndex(of: id) ?? 0) < capacity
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
                isSimulated: bots.contains(id), presence: presence(of: id), place: place(of: id))
        }
    }

    // MARK: Lobby

    /// Keeps the right number of simulated players in the lobby.
    private func arrangeLobby() {
        let leavers = order.filter { !bots.contains($0) && droppedAt[$0] != nil }
        for id in leavers { forget(id) }
        let humans = order.count { !bots.contains($0) }
        let wanted = fillsEmptySeats ? max(0, min(patience.filledSeats, capacity) - humans) : 0
        let current = order.filter { bots.contains($0) }
        for id in current.dropFirst(wanted) { forget(id) }
        addBots(wanted - current.count)
    }

    private func forget(_ id: PlayerID) {
        order.removeAll { $0 == id }
        profiles[id] = nil
        givenFaces[id] = nil
        lastSeen[id] = nil
        droppedAt[id] = nil
        bots.remove(id)
    }

    @discardableResult
    private func addBots(_ count: Int) -> [PlayerID] {
        guard count > 0 else { return [] }
        let taken = Set(givenFaces.values)
        return faces.filter { !taken.contains($0) }.prefix(count).map { face in
            let id = "bot-\(face)"
            bots.insert(id)
            order.append(id)
            givenFaces[id] = face
            profiles[id] = Profile(botID: id, name: "Bot \(face.capitalized)", face: face)
            return id
        }
    }

    private var canStart: Bool { engine == nil && order.prefix(capacity).count >= rules.players.lowerBound }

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
            resetBots()
        case .fillEmptySeats(let fill):
            guard engine == nil else { return }
            fillsEmptySeats = fill
            arrangeLobby()
        case .backToLobby:
            guard let engine, engine.phase == .finished || isShort else { return }
            self.engine = nil
            misdealLeft = 0
            isShort = false
            arrangeLobby()
        }
    }

    private func resetBots() {
        simulated = (engine?.players ?? []).filter { bots.contains($0.id) }.map { .init(id: $0.id) }
    }

    // MARK: Time

    private var isRunning: Bool { engine != nil && misdealLeft <= 0 && !isShort }

    func step(by seconds: TimeInterval) {
        time += seconds
        lastSeen[me] = time
        for id in order where !bots.contains(id) {
            if droppedAt[id] == nil, time - lastSeen[id, default: time] > patience.silence {
                droppedAt[id] = lastSeen[id]
            }
        }
        guard engine != nil else { return arrangeLobby() }

        let gone = Set(order.filter { presence(of: $0) == .gone })
        engine!.absent = gone
        if misdealLeft > 0 {
            misdealLeft -= seconds
            return
        }
        if engine!.needsRedeal {
            engine!.dealAgain()
            resetBots()
            misdealLeft = patience.misdeal
            return
        }
        let present = engine!.players.count { !gone.contains($0.id) }
        isShort = present < rules.players.lowerBound && engine!.phase != .finished
        guard !isShort else { return }

        gameClock.advance(by: seconds)
        engine!.advance()
        // Bots whose seats a friend has taken.
        for bot in bots where !engine!.players.contains(where: { $0.id == bot }) { forget(bot) }
        for index in simulated.indices {
            let id = simulated[index].id
            guard let view = try? engine!.view(for: id) else { continue }
            for action in simulated[index].act(on: view, now: gameClock.now, random: &random) {
                try? engine!.handle(action, from: id)
            }
        }
    }

    // MARK: Snapshots

    /// Everything this one person may see. Only their own cards are ever in it.
    func snapshot(for id: PlayerID) -> Snapshot {
        let hand = try? engine?.view(for: id)
        return Snapshot(
            term: term, people: people, fillsEmptySeats: fillsEmptySeats, canStart: canStart,
            table: engine?.publicTable, hand: hand,
            notice: engine == nil ? nil : (misdealLeft > 0 ? .misdeal : (isShort ? .needPlayers : nil)),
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
        fillsEmptySeats = old.snapshot.fillsEmptySeats
        order = old.snapshot.people.map(\.id)
        for person in old.snapshot.people {
            profiles[person.id] = profiles[person.id]
                ?? Profile(botID: person.id, name: person.name, face: person.face)
            givenFaces[person.id] = person.face
            if person.isSimulated {
                bots.insert(person.id)
            } else if person.id == me || old.alive.contains(person.id) {
                lastSeen[person.id] = time
            } else {
                // The dealer has already been waited for. Anyone else gets the usual time.
                let wasGone = person.id == old.lostDealer || person.presence == .gone
                droppedAt[person.id] = time - (wasGone ? patience.wait : 0)
            }
        }
        guard let table = old.snapshot.table else { return arrangeLobby() }

        var seats = table.seats.map(\.player)
        let gone = Set(seats.map(\.id).filter { presence(of: $0) == .gone })
        if fillsEmptySeats {
            let short = rules.players.lowerBound - (seats.count - gone.count)
            seats += addBots(min(short, capacity - seats.count)).map(player)
        }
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
        resetBots()
        if !roundIsOver { misdealLeft = patience.misdeal }
    }
}
