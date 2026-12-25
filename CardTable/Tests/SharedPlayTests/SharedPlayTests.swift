import Foundation
import Testing
@testable import GameRules
@testable import SharedPlay

/// Several phones joined by a pretend connection that encodes every message, as SharePlay does.
final class Room {
    final class Phone {
        let id: String
        let table: SharedTable
        var isAwake = true
        init(id: String, table: SharedTable) {
            self.id = id
            self.table = table
        }
    }

    let clock = ManualClock(now: 100)
    private(set) var phones: [Phone] = []
    private var mail: [(data: Data, from: String, to: String)] = []
    /// Everything ever delivered, to look for leaks.
    private(set) var delivered: [(message: TableMessage, to: String)] = []
    private var connected: Set<String> = []
    static let faces = ["toad", "goose", "mole", "possum", "badger", "pig", "raccoon", "owl"]

    init(_ ids: String...) {
        for id in ids { join(id) }
    }

    @discardableResult
    func join(_ id: String, as player: String? = nil, perType: Int = 40, opening: SharedTable.Opening = .findOrStart) -> Phone {
        let deck = Deck(
            prompts: (0..<12).map { Prompt(id: "p\($0)", text: "Prompt \($0)") },
            cards: CardType.allCases.flatMap { type in
                (0..<perType).map { Card(id: "\(type)\($0)", type: type, text: "\(type) \($0)") }
            })
        let table = SharedTable(
            phone: id, profile: Profile(id: player ?? "player-\(id)", name: id, face: "toad"),
            faces: Self.faces, deck: deck, opening: opening, clock: clock,
            random: SeededRandom(seed: UInt64(id.utf8.reduce(7) { $0 &* 31 &+ Int($1) }))
        ) { [unowned self] message, destination in
            let data = try! JSONEncoder().encode(message)
            let others = connected.filter { $0 != id }
            switch destination {
            case .everyone: mail += others.map { (data, id, $0) }
            case .phone(let other): if others.contains(other) { mail.append((data, id, other)) }
            }
        }
        let phone = Phone(id: id, table: table)
        phones.append(phone)
        connected.insert(id)
        connectionsChanged()
        return phone
    }

    func leave(_ id: String) {
        phones.removeAll { $0.id == id }
        connected.remove(id)
        connectionsChanged()
    }

    private func connectionsChanged() {
        for phone in phones { phone.table.phonesChanged(to: connected.subtracting([phone.id])) }
    }

    subscript(_ id: String) -> SharedTable { phones.first { $0.id == id }!.table }
    func state(_ id: String) -> SharedTable.State { self[id].state }
    func phase(_ id: String) -> Phase? { state(id).snapshot?.table?.phase }
    var dealers: [String] { phones.filter { $0.table.state.isDealer }.map(\.id) }

    func run(_ seconds: Double, each: () -> Void = {}) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            clock.advance(by: 0.1)
            for phone in phones where phone.isAwake { phone.table.tick() }
            deliver()
            each()
        }
    }

    /// Sleeping phones get their messages when they wake.
    private func deliver() {
        while let index = mail.firstIndex(where: { letter in
            phones.first { $0.id == letter.to }?.isAwake ?? true
        }) {
            let letter = mail.remove(at: index)
            guard let phone = phones.first(where: { $0.id == letter.to }) else { continue }
            let message = try! JSONDecoder().decode(TableMessage.self, from: letter.data)
            delivered.append((message, letter.to))
            phone.table.receive(message, from: letter.from)
        }
    }

    func run(until phase: Phase, on id: String, limit: Double = 200) {
        for _ in 0..<Int(limit * 10) where self.phase(id) != phase { run(0.1) }
    }

    func startGame(from id: String) {
        run(4)
        self[id].start()
        run(0.5)
    }
}

@Suite struct SharedPlayTests {
    @Test func aNearbyHostDealsAtOnceAndGuestsNeverStartTheirOwnTable() {
        let room = Room()
        // The guest's phone comes first in every tie-break, and still must not take over.
        room.join("a", opening: .join)
        room.run(30)
        #expect(room.state("a").snapshot == nil)
        room.join("b", opening: .host)
        room.run(0.2)
        #expect(room.dealers == ["b"])
        #expect(room.state("a").snapshot?.people.count == 2)
    }

    @Test func nearbyGuestsCarryOnWhenTheHostLeaves() {
        let room = Room()
        room.join("b", opening: .host)
        for guest in ["a", "c", "d", "e"] { room.join(guest, opening: .join) }
        room.run(1)
        room["b"].start()
        room.run(1)
        room.leave("b")
        room.run(20)
        #expect(room.dealers == ["a"])
        #expect(room.phase("c") != nil)
    }

    @Test func onePhoneBecomesDealerAndLateArrivalsFollow() {
        let room = Room("b", "c")
        room.run(3)
        #expect(room.dealers == ["b"])
        // A lower ID joining later doesn't take the deal away.
        room.join("a")
        room.run(5)
        #expect(room.dealers == ["b"])
        #expect(room.state("a").snapshot?.people.map(\.id) == ["player-b", "player-c", "player-a"])
        #expect(Set(room.state("a").snapshot!.people.map(\.face)).count == 3)
        #expect(room.state("a").snapshot?.canStart == true)
    }

    @Test func twoPhonesPlayAFullGame() {
        let room = Room("a", "b")
        room.startGame(from: "b")
        #expect(room.state("b").snapshot?.people.count == 2)
        for id in ["a", "b"] { room[id].act(.ready) }
        room.run(until: .build, on: "b")
        let hand = room.state("b").snapshot!.hand!, card = hand.requiredCard ?? hand.hand[0]
        room["b"].act(.place(cardID: card.id))
        room.run(0.2)
        #expect(room.state("b").snapshot?.hand?.onTable == [card])
        room["b"].act(.lockIn)
        room.run(until: .vote, on: "b")
        for id in ["a", "b"] {
            let view = room.state(id).snapshot!.hand!, other = view.table.answers.first { $0.id != view.myAnswer }!.id
            room[id].act(.voteFunniest(other))
            room[id].act(.voteSaboteur(other))
        }
        room.run(0.5)
        #expect(room.phase("a") == .unmask)
        #expect(room.state("a").snapshot?.table?.seats.map(\.score).sorted() == [100, 200])
        room.run(until: .finished, on: "b", limit: 900)
        #expect(room.phase("a") == .finished)
        #expect(room.state("b").snapshot?.table?.winners.isEmpty == false)
        room["b"].backToLobby()
        room.run(1)
        #expect(room.state("a").snapshot?.table == nil)
        #expect(room.state("a").snapshot?.canStart == true)
    }

    @Test func nobodyStartsAlone() {
        let room = Room("a")
        room.run(4)
        room["a"].start()
        room.run(1)
        #expect(room.state("a").snapshot?.people.count == 1)
        #expect(room.state("a").snapshot?.canStart == false)
        #expect(room.phase("a") == nil)

        // One friend is enough.
        room.join("b")
        room.run(2)
        #expect(room.state("a").snapshot?.canStart == true)
        room.leave("b")
        room.run(20)
        #expect(room.state("a").snapshot?.people.count == 1)
        #expect(room.state("a").snapshot?.canStart == false)
    }

    @Test func nobodyIsSentAnotherPlayersCards() {
        let room = Room("a", "b", "c", "d", "watcher")
        room.run(4)
        room["a"].start()
        room.run(300)
        var checked = 0
        for (message, phone) in room.delivered {
            guard case .snapshot(let snapshot) = message, let table = snapshot.table else { continue }
            if let hand = snapshot.hand { #expect(hand.me == "player-\(phone)") }
            // Votes and the saboteur stay out of the public part until the unmask.
            if ![.unmask, .finished].contains(table.phase) { #expect(table.result == nil) }
            checked += 1
        }
        #expect(checked > 500)
    }

    @Test func someoneJoiningMidGameWatchesThenPlays() {
        let room = Room("a", "b", "c", "d")
        room.startGame(from: "a")
        room.join("e")
        room.run(2)
        let watching = room.state("e").snapshot!
        #expect(watching.hand == nil)
        #expect(watching.table?.round == 1)
        #expect(watching.people.first { $0.id == "player-e" }?.place == .nextRound)
        room.run(until: .unmask, on: "e")
        room.run(until: .role, on: "e")
        #expect(room.state("e").snapshot?.hand?.hand.count == 7)
        #expect(room.state("a").snapshot?.table?.seats.count == 5)
    }

    @Test func ninthPersonOnlyWatches() {
        let room = Room("a", "b", "c", "d", "e", "f", "g", "h", "i")
        room.startGame(from: "a")
        #expect(room.state("i").snapshot?.hand == nil)
        #expect(room.state("i").snapshot?.people.last?.place == .tableFull)
        #expect(room.state("a").snapshot?.table?.seats.count == 8)
    }

    @Test func droppedPlayerComesBackToTheirSeat() {
        let room = Room("a", "b", "c", "d", "e")
        room.startGame(from: "a")
        let hand = room.state("c").snapshot!.hand!.hand
        room.leave("c")
        room.run(1)
        func presence() -> Person.Presence? {
            room.state("b").snapshot?.people.first { $0.id == "player-c" }?.presence
        }
        #expect(presence() == .backSoon)
        #expect(room.state("b").snapshot?.isRunning == true)
        // SharePlay hands out a new connection, but it is the same player.
        room.join("z", as: "player-c")
        room.run(1)
        #expect(presence() == .here)
        #expect(Set(room.state("z").snapshot!.hand!.hand) == Set(hand))
        room.leave("z")
        room.run(16)
        #expect(presence() == .gone)
    }

    /// Whoever drops out, saboteur or not, and whether or not their phone was dealing.
    @Test(arguments: ["a", "b"]) func gameForTwoPausesWhenOneDropsOutAndResumes(leaver: String) {
        for saboteurLeaves in [true, false] {
            let room = Room("a", "b"), other = leaver == "a" ? "b" : "a"
            room.startGame(from: "a")
            // Play on until the right one of them is the saboteur.
            for _ in 0..<6 {
                room.run(until: .role, on: other)
                if room.state(leaver).snapshot!.hand!.isSaboteur == saboteurLeaves { break }
                room.run(until: .unmask, on: other)
            }
            guard room.state(leaver).snapshot!.hand!.isSaboteur == saboteurLeaves else { continue }
            room.run(until: .build, on: other)
            let before = room.state(other).snapshot!.table!
            room.leave(leaver)
            var sawMisdeal = false
            room.run(20) { if room.state(other).snapshot?.notice == .misdeal { sawMisdeal = true } }
            #expect(room.state(other).snapshot?.notice == .needPlayers)
            #expect(room.state(other).snapshot?.isRunning == false)
            #expect(!sawMisdeal)
            let left = room.state(other).countdown!.remaining
            room.run(20)
            #expect(room.state(other).countdown!.remaining == left)

            room.join("z", as: "player-\(leaver)")
            room.run(5)
            let after = room.state("z").snapshot!
            #expect(after.isRunning)
            #expect(after.notice == nil)
            #expect(after.hand != nil)
            #expect(after.table?.round == before.round)
            #expect(after.table?.seats.map(\.score) == before.seats.map(\.score))
        }
    }

    @Test func threeCarryOnAsTwo() {
        let room = Room("a", "b", "c")
        room.startGame(from: "a")
        room.leave("c")
        room.run(30)
        #expect(room.state("b").snapshot?.isRunning == true)
        room.run(until: .finished, on: "b", limit: 900)
        #expect(room.phase("a") == .finished)
    }

    @Test func roundIsDealtAgainOnlyWhenTheSaboteurIsGone() {
        for leaverIsSaboteur in [true, false] {
            let room = Room("a", "b", "c", "d", "e", "f")
            room.startGame(from: "a")
            for id in ["a", "b", "c", "d", "e", "f"] { room[id].act(.ready) }
            room.run(until: .prompt, on: "a")
            let saboteur = room.phones.first { $0.table.state.snapshot!.hand!.isSaboteur }!.id
            // Leave a dealer in place so only the saboteur's own phone is tested.
            let leaver = leaverIsSaboteur
                ? saboteur : ["b", "c", "d", "e", "f"].first { $0 != saboteur }!
            guard leaver != "a" else { continue }
            let watcher = ["b", "c", "d", "e", "f"].first { $0 != leaver }!
            room.leave(leaver)
            var sawMisdeal = false
            room.run(20) { if room.state(watcher).snapshot?.notice == .misdeal { sawMisdeal = true } }
            #expect(sawMisdeal == leaverIsSaboteur)
            #expect(room.state(watcher).snapshot?.table?.round == 1)
        }
    }

    @Test func everyPhoneStopsWhenTheDealerSleepsAndCarriesOnAfterwards() {
        let room = Room("a", "b", "c", "d")
        room.startGame(from: "a")
        room.run(until: .build, on: "b")
        room.run(2)
        room.phones[0].isAwake = false
        room.run(5)
        for id in ["b", "c", "d"] { #expect(room.state(id).isWaitingForDealer) }
        let left = room.state("b").countdown!.remaining
        room.run(5)
        #expect(room.state("b").countdown!.remaining == left)
        room.phones[0].isAwake = true
        room.run(1)
        #expect(room.dealers == ["a"])
        #expect(!room.state("b").isWaitingForDealer)
        #expect(room.phase("b") == .build)
        #expect(room.state("b").countdown!.remaining > left - 5)
        #expect(room.state("a").snapshot!.people.allSatisfy { $0.presence == .here })
    }

    @Test func anotherPhoneTakesOverAndKeepsTheScores() {
        let room = Room("a", "b", "c", "d", "e")
        room.startGame(from: "a")
        room.run(until: .vote, on: "b")
        for id in ["a", "b", "c", "d", "e"] {
            let hand = room.state(id).snapshot!.hand!
            let other = hand.table.answers.first { $0.id != hand.myAnswer }!.id
            room[id].act(.voteFunniest(other))
            room[id].act(.voteSaboteur(other))
        }
        room.run(1)
        room.run(until: .build, on: "b")
        let before = room.state("b").snapshot!.table!
        #expect(before.round == 2)
        #expect(before.seats.map(\.score).reduce(0, +) >= 500)

        room.phones[0].isAwake = false
        room.run(14)
        #expect(room.dealers == ["a"])  // It still thinks so, but it is asleep.
        room.run(6)
        let after = room.state("c").snapshot!
        #expect(room.state("b").isDealer)
        #expect(after.term == 2)
        #expect(after.table?.round == 2)
        #expect(after.table?.seats.map(\.score) == before.seats.map(\.score))
        #expect(after.table?.prompt != before.prompt)
        #expect(after.people.first { $0.id == "player-a" }?.presence == .gone)

        // The old dealer wakes, listens, and joins in as a player.
        room.phones[0].isAwake = true
        room.run(4)
        #expect(room.dealers == ["b"])
        #expect(room.state("a").snapshot?.term == 2)
        #expect(room.state("a").snapshot?.hand?.me == "player-a")
        #expect(room.state("c").snapshot?.people.first { $0.id == "player-a" }?.presence == .here)
    }

    @Test func nextInLineTakesOverWhenTwoPhonesAreLost() {
        let room = Room("a", "b", "c", "d", "e", "f")
        room.startGame(from: "a")
        room.leave("a")
        room.leave("b")
        room.run(25)
        #expect(room.dealers == ["c"])
        #expect(room.state("d").snapshot?.isRunning == true)
    }

    @Test func lastPhoneCanGoBackToTheLobby() {
        let room = Room("a", "b")
        room.startGame(from: "a")
        room.leave("a")
        room.run(22)
        #expect(room.dealers == ["b"])
        #expect(room.state("b").snapshot?.notice == .needPlayers)
        room["b"].backToLobby()
        room.run(1)
        #expect(room.state("b").snapshot?.table == nil)
        #expect(room.state("b").snapshot?.people.count == 1)
    }

    @Test func restartedPhoneWaitsForTheGameInsteadOfDealingItsOwn() {
        let room = Room("b", "c", "d", "e")
        room.startGame(from: "b")
        room.leave("b")
        room.join("a", as: "player-b")
        room.run(10)
        #expect(!room.dealers.contains("a"))
        room.run(10)
        #expect(room.dealers == ["c"])
        #expect(room.state("a").snapshot?.hand?.me == "player-b")
    }

    @Test func finalScoresSurviveLosingTheDealer() {
        let room = Room("a", "b", "c", "d")
        room.startGame(from: "a")
        room.run(until: .finished, on: "b", limit: 900)
        let winners = room.state("b").snapshot!.table!.winners
        room.leave("a")
        room.run(20)
        #expect(room.dealers == ["b"])
        #expect(room.phase("c") == .finished)
        #expect(room.state("c").snapshot?.table?.winners == winners)
        room["c"].backToLobby()
        room.run(1)
        #expect(room.state("c").snapshot?.table == nil)
    }
}
