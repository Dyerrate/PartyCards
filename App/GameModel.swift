import Foundation
import GameRules
import LocalPlay
import NearbyPlay
import Observation
import SharedPlay
import UIKit

/// Settings for testing, passed as launch arguments, for example `-seed 42 -saboteur you`.
struct LaunchOptions {
    var seed: UInt64?
    var saboteur: PlayerID?
    var speed = 1.0
    var deck = "deck"
    /// Opens a shared table with no connection, to try the lobby in the simulator.
    var opensLobby = false
    /// How many simulated players a one-phone game starts with.
    var bots: Int?
    /// Starts a one-phone game at once and plays it without anyone touching the phone.
    var plays = false
    /// Prints when each phase starts, and every round's votes and points.
    var logs = false
    /// Opens one screen of the gallery by name. `list` prints the names. Debug builds only.
    var screen: String?
    var opensGallery = false

    init(defaults: UserDefaults = .standard) {
        seed = defaults.string(forKey: "seed").flatMap { UInt64($0) }
        saboteur = defaults.string(forKey: "saboteur")
        if let value = defaults.string(forKey: "speed").flatMap({ Double($0) }), value > 0 { speed = value }
        if let name = defaults.string(forKey: "deck") { deck = name }
        opensLobby = defaults.bool(forKey: "lobby")
        bots = defaults.string(forKey: "bots").flatMap { Int($0) }
        plays = defaults.bool(forKey: "autoplay")
        logs = defaults.bool(forKey: "log")
        screen = defaults.string(forKey: "screen")
        opensGallery = defaults.bool(forKey: "gallery")
    }
}

@MainActor @Observable
final class GameModel {
    /// What everyone can see. Nil when no game is on.
    private(set) var table: PublicTable?
    /// This player's own view. Nil for anyone who is only watching.
    private(set) var view: PlayerView?
    /// Everyone in a shared game or its lobby. Empty in a one-phone game.
    private(set) var people: [Person] = []
    /// How each player looks at the table.
    private(set) var looks = SeatLooks()
    /// The shared table without its game. Nil until a dealer is found.
    private(set) var lobby: Lobby?
    private(set) var notice: Notice?
    /// The dealer's phone has gone quiet, so every timer is stopped.
    private(set) var isWaitingForDealer = false
    /// How the phones at this table are connected. Nil on one phone.
    private(set) var connection: Connection?
    var isShared: Bool { connection != nil }
    /// Whoever is first in line at the door, while someone can be let in.
    private(set) var visitor: Visit?
    let nearby = NearbyModel()
    /// Name and face, kept for next time.
    private(set) var profile: Profile?
    private(set) var secondsLeft: Int?
    /// How long the visible timer started with.
    private(set) var secondsTotal = 1
    private(set) var startError: String?
    private(set) var opponentRange: ClosedRange<Int>?
    var opponents = 4

    let options: LaunchOptions
    private var deck: Deck?
    @ObservationIgnored private var game: LocalGame?
    @ObservationIgnored private var clock: PausableClock
    @ObservationIgnored private var shared: SharedTable?
    @ObservationIgnored private var link: SharePlayLink?
    @ObservationIgnored private var nearbyLink: NearbyLink?
    @ObservationIgnored private var nearbyPhones = 0
    @ObservationIgnored private var requests: [JoinRequest] = []
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var isActive = true
    @ObservationIgnored private var isAskingToLeave = false
    #if DEBUG
    @ObservationIgnored private var stand: StandIn?
    @ObservationIgnored private var journal = Journal()
    #endif

    enum Connection { case faceTime, nearby }

    struct Lobby: Equatable {
        var isHost: Bool
        var hostName: String
        var canStart: Bool
        var capacity: Int
        var bots: Int
        var mostBots: Int
    }

    struct Visit: Identifiable, Equatable {
        let id: UUID
        let visitor: Visitor
        /// Also on the visitor's own screen.
        let code: String
    }

    var playerID: PlayerID { profile?.id ?? Self.savedPlayerID }

    init(options: LaunchOptions) {
        self.options = options
        clock = PausableClock(rate: options.speed)
        do {
            guard let url = Bundle.main.url(forResource: options.deck, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let deck = try Deck.load(from: url)
            self.deck = deck
            opponentRange = LocalGame.opponentRange(deck: deck)
            if let range = opponentRange {
                opponents = options.bots ?? opponents
                opponents = min(max(opponents, range.lowerBound), range.upperBound)
            } else {
                startError = "This deck has too few cards for a game."
            }
        } catch {
            startError = "The card deck couldn’t be loaded."
        }
        if let name = UserDefaults.standard.string(forKey: "playerName"), !name.isEmpty {
            profile = Profile(
                id: Self.savedPlayerID, name: name, face: UserDefaults.standard.string(forKey: "playerFace"))
        }
        nearby.visitor = { [weak self] in
            self?.profile.map { Visitor(name: $0.name, face: $0.face ?? Face.toad.rawValue) }
        }
        nearby.onHost = { [weak self] in self?.sitDown(NearbyLink(), as: .host) }
        nearby.onLetIn = { [weak self] in self?.sitDown(NearbyLink($0), as: .join) }
        nearby.onHostDenied = { [weak self] in self?.quit() }
        if options.opensLobby { openSharedTable(over: .faceTime, phone: "this", send: { _, _ in }) }
        #if DEBUG
        if options.plays {
            start()
            stand = StandIn(seed: options.seed ?? 1)
        }
        #endif
    }

    func start() {
        guard let deck else { return }
        var rules = RuleSet()
        rules.forcedSaboteur = options.saboteur
        clock = PausableClock(rate: options.speed)
        do {
            let random: any RandomNumberGenerator =
                options.seed.map { SeededRandom(seed: $0) } ?? SystemRandomNumberGenerator()
            game = try LocalGame(
                name: profile?.name ?? "You", opponents: opponents, deck: deck, rules: rules, clock: clock,
                random: random)
            startError = nil
            refresh()
        } catch {
            startError = "The game couldn’t start."
        }
    }

    /// Stops a one-phone game's timers while the player decides whether to leave. Nobody can stop
    /// a shared game for the others.
    func pauseSoloGame(_ isPaused: Bool) {
        isAskingToLeave = isPaused
        moveClock()
    }

    private func moveClock() {
        if isActive && !isAskingToLeave { clock.resume() } else { clock.pause() }
    }

    func whoIsMissing(besides me: PlayerID) -> Person? {
        people.first { $0.presence == .backSoon && $0.id != me }
    }

    /// Leaves the game, and the shared session if there is one.
    func quit() {
        link?.leave()
        link = nil
        nearbyLink?.leave()
        nearbyLink = nil
        closeTable()
    }

    private func closeTable() {
        isAskingToLeave = false
        game = nil
        shared = nil
        connection = nil
        requests = []
        visitor = nil
        nearbyPhones = 0
        table = nil
        view = nil
        people = []
        lobby = nil
        notice = nil
        isWaitingForDealer = false
        secondsLeft = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Keeps whichever game is on moving, for as long as the app is open.
    func run() async {
        while !Task.isCancelled {
            nearby.tick(isActive: isActive)
            if game != nil {
                game?.step()
                #if DEBUG
                if let view, let action = stand?.next(on: view, now: clock.now) { play(action) }
                #endif
                refresh()
            } else if let shared, !isAsleep {
                shared.tick()
                refresh()
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func scenePhaseChanged(isActive: Bool, isInBackground: Bool) {
        self.isActive = isActive
        moveClock()
        // A call banner or Control Center doesn't stop a shared game. Leaving the app does.
        let isBack = isAsleep && !isInBackground
        isAsleep = isInBackground
        if isBack {
            nearbyLink?.wake()
            nearby.wake()
        }
    }

    // MARK: Playing together

    private static let savedPlayerID: PlayerID = {
        if let saved = UserDefaults.standard.string(forKey: "playerID") { return saved }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "playerID")
        return new
    }()

    /// Picks up shared sessions, whether started here or by someone else on the call.
    func listenForSharePlay() async {
        for await session in PlayTogether.sessions() {
            nearby.stop()
            quit()
            link = SharePlayLink(
                session: session,
                onPhones: { [weak self] in self?.shared?.phonesChanged(to: $0) },
                onMessage: { [weak self] in
                    self?.shared?.receive($0, from: $1)
                    self?.refresh()
                },
                onEnd: { [weak self] in
                    self?.link = nil
                    self?.closeTable()
                })
            openSharedTable(over: .faceTime, phone: link!.phone, send: { [weak link] in link?.send($0, to: $1) })
            link?.join()
        }
    }

    /// Hosts a table in the same room, or joins one after being let in.
    private func sitDown(_ link: NearbyLink, as opening: SharedTable.Opening) {
        quit()
        nearbyLink = link
        link.onPhones = { [weak self] in
            self?.nearbyPhones = $0.count
            self?.shared?.phonesChanged(to: $0)
        }
        link.onMessage = { [weak self] data, phone in
            guard let message = try? JSONDecoder().decode(TableMessage.self, from: data) else { return }
            self?.shared?.receive(message, from: phone)
            self?.refresh()
        }
        link.onRequests = { [weak self] in
            self?.requests = $0
            self?.answerDoor()
        }
        link.onDenied = { [weak self] in self?.nearby.noteDenial() }
        openSharedTable(over: .nearby, opening: opening, phone: link.phone) { [weak link] message, destination in
            guard let data = try? JSONEncoder().encode(message) else { return }
            switch destination {
            case .everyone: link?.sendToEveryone(data)
            case .phone(let id): link?.send(data, to: id)
            }
        }
        link.start()
    }

    /// Whoever deals keeps the door. Nobody can come in while a round is being played.
    private func answerDoor() {
        guard let nearbyLink else { return }
        guard let state = shared?.state, state.isDealer, let snapshot = state.snapshot,
              let host = snapshot.people.first(where: { $0.id == snapshot.host }) else {
            nearbyLink.setDoor(nil)
            if visitor != nil { visitor = nil }
            return
        }
        let isBusy = switch snapshot.table?.phase {
        case nil, .unmask, .finished: false
        case .role, .prompt, .build, .reveal, .vote: snapshot.notice != .needPlayers
        }
        nearbyLink.setDoor(
            TableSign(host: Visitor(name: host.name, face: host.face), phones: nearbyPhones + 1, isBusy: isBusy))
        let next = isBusy ? nil : requests.first.map { Visit(id: $0.id, visitor: $0.visitor, code: $0.code) }
        if next != visitor { visitor = next }
    }

    func answerVisitor(letIn: Bool) {
        guard let request = requests.first(where: { $0.id == visitor?.id }) else { return }
        nearbyLink?.respond(to: request, letIn: letIn)
    }

    private func openSharedTable(
        over connection: Connection, opening: SharedTable.Opening = .findOrStart, phone: String,
        send: @escaping (TableMessage, SharedTable.Destination) -> Void
    ) {
        guard let deck else { return }
        var patience = PatienceRules()
        // So two people can start at once.
        patience.filledSeats = 4
        shared = SharedTable(
            phone: phone, profile: profile ?? Profile(id: Self.savedPlayerID, name: "Guest", face: nil),
            faces: Face.allCases.map(\.rawValue), deck: deck, patience: patience,
            opening: opening, clock: AlwaysOnClock(), random: SystemRandomNumberGenerator(), send: send)
        self.connection = connection
        // SharePlay may drop a phone that locks itself.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func saveProfile(name: String, face: Face) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Profile(id: Self.savedPlayerID, name: trimmed, face: face.rawValue)
        UserDefaults.standard.set(new.name, forKey: "playerName")
        UserDefaults.standard.set(new.face, forKey: "playerFace")
        profile = new
        shared?.setProfile(new)
        refresh()
    }

    func dealCards() { changeSharedTable { $0.start() } }

    func setBots(_ count: Int) {
        let friends = people.count { !$0.isSimulated }
        changeSharedTable { $0.fillSeats(upTo: friends + count) }
    }

    func backToLobby(addingBots: Bool = false) {
        changeSharedTable {
            $0.backToLobby()
            if addingBots { $0.fillSeats(upTo: 4) }
        }
    }

    private func changeSharedTable(_ change: (SharedTable) -> Void) {
        if let shared { change(shared) }
        refresh()
    }

    /// Another round of games: straight away on one phone, or through the lobby together.
    func playAgain() {
        if isShared { backToLobby() } else { start() }
    }

    // MARK: Moves

    func ready() { play(.ready) }
    func place(_ card: Card) { play(.place(cardID: card.id)) }
    func takeBack(_ card: Card) { play(.takeBack(cardID: card.id)) }
    func lockIn() { play(.lockIn) }
    func voteFunniest(_ answer: AnswerID) { play(.voteFunniest(answer)) }
    func voteSaboteur(_ answer: AnswerID) { play(.voteSaboteur(answer)) }

    func skipWait() {
        // The phase may have ended just before the tap, which is fine to ignore.
        try? game?.skipWait()
        refresh()
    }

    /// The screens only offer legal moves, so a refusal means time ran out mid-tap.
    private func play(_ action: PlayerAction) {
        if let shared { shared.act(action) } else { try? game?.play(action) }
        refresh()
    }

    /// Publishes only real changes, so the screens don't redraw ten times a second.
    private func refresh() {
        let countdown: Countdown?
        if let game {
            show(table: game.view.table, view: game.view)
            show(people: [], in: game.view.table)
            countdown = game.countdown
        } else if let state = shared?.state {
            let snapshot = state.snapshot
            show(table: snapshot?.table, view: snapshot?.hand)
            show(people: snapshot?.people ?? [], in: snapshot?.table)
            let newLobby = snapshot.map { lobby(from: $0, isHost: state.isDealer) }
            if newLobby != lobby { lobby = newLobby }
            if snapshot?.notice != notice { notice = snapshot?.notice }
            if state.isWaitingForDealer != isWaitingForDealer { isWaitingForDealer = state.isWaitingForDealer }
            countdown = state.countdown
            answerDoor()
        } else {
            return
        }
        let seconds = countdown.map { Int($0.remaining.rounded(.up)) }
        if seconds != secondsLeft { secondsLeft = seconds }
        let total = countdown.map { max(1, Int($0.total.rounded(.up))) } ?? 1
        if total != secondsTotal { secondsTotal = total }
    }

    private func lobby(from snapshot: Snapshot, isHost: Bool) -> Lobby {
        let bots = snapshot.people.count { $0.isSimulated }
        let friends = snapshot.people.count { !$0.isSimulated && $0.place == .seated }
        return Lobby(
            isHost: isHost, hostName: snapshot.people.first(where: { $0.id == snapshot.host })?.name ?? "the host",
            canStart: snapshot.canStart, capacity: snapshot.capacity, bots: bots,
            mostBots: max(0, snapshot.capacity - friends))
    }

    private func show(table newTable: PublicTable?, view newView: PlayerView?) {
        if newTable != table {
            table = newTable
            #if DEBUG
            if options.logs, let newTable { journal.note(newTable) }
            #endif
        }
        if newView != view { view = newView }
    }

    private var myFace: Face { profile?.face.flatMap(Face.init) ?? .toad }

    private func show(people newPeople: [Person], in table: PublicTable?) {
        if newPeople != people { people = newPeople }
        let newLooks = newPeople.isEmpty ? SeatLooks(seats: table?.seats ?? [], mine: myFace) : SeatLooks(people: newPeople)
        if newLooks != looks { looks = newLooks }
    }
}

#if DEBUG
extension GameModel {
    /// A moment for the gallery, with nothing behind it.
    struct Pose {
        var table: PublicTable?
        var view: PlayerView?
        var people: [Person] = []
        var lobby: Lobby?
        var connection: Connection?
        var notice: Notice?
        var isWaitingForDealer = false
        var countdown: Countdown?
        var visitor: Visit?
        var profile = Profile(id: "sam", name: "Sam", face: "toad")
    }

    func hold(_ pose: Pose) {
        table = pose.table
        view = pose.view
        people = pose.people
        looks = SeatLooks(people: pose.people)
        lobby = pose.lobby
        connection = pose.connection
        notice = pose.notice
        isWaitingForDealer = pose.isWaitingForDealer
        visitor = pose.visitor
        profile = pose.profile
        secondsLeft = pose.countdown.map { Int($0.remaining.rounded(.up)) }
        secondsTotal = pose.countdown.map { max(1, Int($0.total.rounded(.up))) } ?? 1
    }
}
#endif

enum AppIdentity {
    /// Set by GAME_NAME in Config/Game.xcconfig.
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
    }
}
