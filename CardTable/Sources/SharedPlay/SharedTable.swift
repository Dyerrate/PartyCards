import Foundation
import GameRules

/// One phone's side of a shared game. Any phone can become the dealer.
///
/// It knows nothing about SharePlay: whoever owns it delivers messages both ways, says which
/// phones are connected, and calls `tick()` about ten times a second while the app is open.
/// Not calling it is how a sleeping phone behaves, and is handled.
public final class SharedTable {
    /// A connected phone. SharePlay gives a new one each time someone joins.
    public typealias PhoneID = String

    public enum Destination: Hashable, Sendable {
        case everyone
        case phone(PhoneID)
    }

    public enum Opening: Sendable {
        /// Look for a game, and start one if there is none. For SharePlay, where nobody hosts.
        case findOrStart
        /// Deal from the first moment.
        case host
        /// Wait for the game this phone was let into, however long it takes to reach.
        case join
    }

    public struct State: Equatable, Sendable {
        /// Nil until this phone has found or become a dealer.
        public var snapshot: Snapshot?
        public var countdown: Countdown?
        /// The dealer's phone has gone quiet and every timer is stopped.
        public var isWaitingForDealer = false
        public var isDealer = false
    }

    public private(set) var state = State()
    public private(set) var profile: Profile

    private let phone: PhoneID
    private let deck: Deck
    private let rules: RuleSet
    private let patience: PatienceRules
    private let faces: [String]
    private let clock: any GameClock
    private let opening: Opening
    private var random: RandomSource
    private let send: (TableMessage, Destination) -> Void

    private struct Peer {
        var profile: Profile?
        var term = 0
        var lastHeard: TimeInterval
    }

    private var peers: [PhoneID: Peer] = [:]
    private var dealer: Dealer?
    private var dealerPhone: PhoneID?
    private var lastTick: TimeInterval
    private var lastHello = -TimeInterval.infinity
    private var lastSent: [PhoneID: (snapshot: Snapshot, time: TimeInterval)] = [:]
    private var sequence = 0

    /// When the dealer was last heard from, or when this phone joined.
    private var lastSnapshotAt: TimeInterval
    /// A dealer that slept too long listens first, because someone else may be dealing by now.
    private var listensUntil: TimeInterval?

    // Public facts each phone keeps in case it has to take over.
    private var bestAnswer: BestAnswer?
    private var usedPrompts: Set<Prompt> = []

    /// How long a new phone looks for a dealer before becoming one.
    private static let searchTime: TimeInterval = 2
    /// How often to repeat a snapshot or greeting when nothing changed.
    private static let heartbeat: TimeInterval = 1

    public init(
        phone: PhoneID, profile: Profile, faces: [String], deck: Deck, rules: RuleSet = RuleSet(),
        patience: PatienceRules = PatienceRules(), opening: Opening = .findOrStart, clock: any GameClock,
        random: any RandomNumberGenerator, send: @escaping (TableMessage, Destination) -> Void
    ) {
        self.phone = phone
        self.profile = profile
        self.faces = faces
        self.deck = deck
        self.rules = rules
        self.patience = patience
        self.opening = opening
        self.clock = clock
        self.random = RandomSource(random)
        self.send = send
        lastTick = clock.now
        lastSnapshotAt = clock.now
    }

    // MARK: From the player

    public func act(_ action: PlayerAction) { request(.act(action)) }
    public func start() { request(.start) }
    public func setFillsEmptySeats(_ fill: Bool) { request(.fillEmptySeats(fill)) }
    public func backToLobby() { request(.backToLobby) }

    public func setProfile(_ profile: Profile) {
        self.profile = profile
        dealer?.greet(profile)
        sayHello()
        publish()
    }

    private func request(_ request: TableMessage.Request) {
        guard !state.isWaitingForDealer else { return }
        if let dealer {
            dealer.handle(request, from: profile.id)
            publish()
        } else if let dealerPhone {
            send(.request(request), .phone(dealerPhone))
        }
    }

    // MARK: From the network

    /// The other phones in the session right now.
    public func phonesChanged(to phones: Set<PhoneID>) {
        for gone in Set(peers.keys).subtracting(phones) {
            if let id = peers[gone]?.profile?.id { dealer?.lost(id) }
            peers[gone] = nil
            lastSent[gone] = nil
        }
        let added = phones.subtracting(peers.keys).subtracting([phone])
        for new in added { peers[new] = Peer(lastHeard: clock.now) }
        if !added.isEmpty { sayHello() }
    }

    public func receive(_ message: TableMessage, from sender: PhoneID) {
        switch message {
        case .hello(let hello):
            // The same person coming back with a new connection replaces the old one.
            for (other, peer) in peers where other != sender && peer.profile?.id == hello.profile.id {
                peers[other]?.profile = nil
            }
            peers[sender] = Peer(profile: hello.profile, term: hello.term, lastHeard: clock.now)
            dealer?.greet(hello.profile)
        case .snapshot(let snapshot):
            peers[sender]?.lastHeard = clock.now
            accept(snapshot, from: sender)
        case .request(let request):
            guard let id = peers[sender]?.profile?.id else { return }
            dealer?.handle(request, from: id)
            publish()
        }
    }

    private func accept(_ snapshot: Snapshot, from sender: PhoneID) {
        if let mine = state.snapshot {
            let current = dealer == nil ? dealerPhone : phone
            if sender == current {
                guard snapshot.term > mine.term || snapshot.sequence > mine.sequence else { return }
            } else {
                // Two phones both think they are dealing. Every phone settles it the same way:
                // the later term, then a game over a lobby, then the lower ID.
                if snapshot.term != mine.term {
                    guard snapshot.term > mine.term else { return }
                } else if (snapshot.table == nil) != (mine.table == nil) {
                    guard snapshot.table != nil else { return }
                } else if let current, sender > current {
                    return
                }
            }
        }
        dealer = nil
        listensUntil = nil
        lastSent = [:]
        dealerPhone = sender
        lastSnapshotAt = clock.now
        show(snapshot)
        state.countdown = snapshot.countdown
        state.isDealer = false
        state.isWaitingForDealer = false
    }

    // MARK: Time

    public func tick() {
        let now = clock.now
        let elapsed = now - lastTick
        lastTick = now
        // This phone was asleep. The others' silence during that time means nothing.
        if elapsed > 1 {
            lastSnapshotAt += elapsed
            for id in peers.keys { peers[id]!.lastHeard += elapsed }
        }

        if now - lastHello >= Self.heartbeat { sayHello() }

        if let dealer {
            if elapsed >= patience.wait, !peers.isEmpty { listensUntil = now + Self.searchTime }
            if let until = listensUntil {
                guard now >= until else {
                    state.isWaitingForDealer = true
                    return
                }
                listensUntil = nil
            }
            state.isWaitingForDealer = false
            dealer.step(by: min(elapsed, 0.5))
            publish()
        } else if state.snapshot == nil {
            if opening == .host { becomeDealer() }
            guard opening == .findOrStart else { return }
            // Wait if someone here already knows a dealer, even one that is quiet for now.
            let gameExists = peers.values.contains { $0.term > 0 }
            let isFirst = !peers.contains { isAlive($0.value) && $0.key < phone }
            let waited = now - lastSnapshotAt
            if !gameExists, waited >= Self.searchTime * (isFirst ? 1 : 3) { becomeDealer() }
        } else {
            followDealer(elapsed: elapsed)
        }
    }

    private func isAlive(_ peer: Peer) -> Bool { lastTick - peer.lastHeard <= patience.silence }

    private func followDealer(elapsed: TimeInterval) {
        let silence = lastTick - lastSnapshotAt
        let isConnected = dealerPhone.map { peers[$0] != nil } ?? false
        state.isWaitingForDealer = silence > patience.silence || !isConnected
        guard state.isWaitingForDealer else {
            if state.snapshot?.isRunning == true, let old = state.countdown {
                state.countdown = Countdown(remaining: max(0, old.remaining - elapsed), total: old.total)
            }
            return
        }
        // Phones step in one after the other, in case the first in line is gone as well.
        let rank = peers.count { id, peer in
            id != dealerPhone && isAlive(peer) && peer.term == state.snapshot!.term
                && isAhead(id, peer.profile?.id)
        }
        if silence >= patience.wait + 2 * Double(rank) { becomeDealer() }
    }

    /// Players take over before people who are only watching.
    private func isAhead(_ other: PhoneID, _ player: PlayerID?) -> Bool {
        let seats = state.snapshot?.table?.seats.map(\.id) ?? []
        guard !seats.isEmpty else { return other < phone }
        let theySit = player.map(seats.contains) ?? false, iSit = seats.contains(profile.id)
        return theySit == iSit ? other < phone : theySit
    }

    private func becomeDealer() {
        let old = state.snapshot
        let lostDealer = dealerPhone.flatMap { knownPlayers[$0] }
        let inheritance = old.map { snapshot in
            Dealer.Inheritance(
                snapshot: snapshot, lostDealer: lostDealer, bestAnswer: bestAnswer, usedPrompts: usedPrompts,
                alive: Set(peers.values.filter(isAlive).compactMap { $0.profile?.id }))
        }
        let highest = max(old?.term ?? 0, peers.values.map(\.term).max() ?? 0)
        let dealer = Dealer(
            term: highest + 1, me: profile, deck: deck, rules: rules, patience: patience, faces: faces,
            random: SeededRandom(seed: random.next()), inherited: inheritance)
        for (_, peer) in peers.sorted(by: { $0.key < $1.key }) where isAlive(peer) {
            if let profile = peer.profile { dealer.greet(profile) }
        }
        self.dealer = dealer
        dealerPhone = nil
        state.isDealer = true
        state.isWaitingForDealer = false
        publish()
    }

    // MARK: Sending

    private func sayHello() {
        lastHello = clock.now
        send(.hello(.init(profile: profile, term: state.snapshot?.term ?? 0)), .everyone)
    }

    /// Shows the dealer's own view here and sends every other phone its own.
    private func publish() {
        guard let dealer, listensUntil == nil else { return }
        sequence += 1
        var mine = dealer.snapshot(for: profile.id)
        mine.sequence = sequence
        show(mine)
        state.countdown = mine.countdown
        for (id, peer) in peers {
            guard let player = peer.profile?.id else { continue }
            var snapshot = dealer.snapshot(for: player)
            snapshot.sequence = sequence
            if let last = lastSent[id], clock.now - last.time < Self.heartbeat,
               !snapshot.isWorthSending(after: last.snapshot) { continue }
            lastSent[id] = (snapshot, clock.now)
            send(.snapshot(snapshot), .phone(id))
        }
    }

    /// Remembers which player each phone belonged to, even after it leaves.
    private var knownPlayers: [PhoneID: PlayerID] = [:]

    private func show(_ snapshot: Snapshot) {
        for (id, peer) in peers {
            if let player = peer.profile?.id { knownPlayers[id] = player }
        }
        state.snapshot = snapshot
        guard let table = snapshot.table else {
            bestAnswer = nil
            usedPrompts = []
            return
        }
        usedPrompts.insert(table.prompt)
        if let final = table.bestAnswer { bestAnswer = final }
        guard let result = table.result else { return }
        for answer in table.answers {
            let votes = result.funnyVotes[answer.id, default: 0]
            if votes > (bestAnswer?.votes ?? 0), let author = result.authors[answer.id] {
                bestAnswer = BestAnswer(prompt: table.prompt, cards: answer.cards, author: author,
                    authorName: table.seats.first { $0.id == author }?.player.name ?? "", votes: votes)
            }
        }
    }
}
