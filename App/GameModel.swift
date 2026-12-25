import Foundation
import GameRules
import NearbyPlay
import Observation
import SharedPlay
import UIKit
#if DEBUG
import StandIns
#endif

/// Settings for testing, passed as launch arguments, for example `-log YES`.
struct LaunchOptions {
    /// Opens a shared table with no connection, to try the lobby in the simulator.
    var opensLobby = false
    /// Prints when each phase starts, and every round's votes and points. Debug builds only.
    var logs = false
    /// Opens one screen of the gallery by name. `list` prints the names. Debug builds only.
    var screen: String?
    var opensGallery = false

    init(defaults: UserDefaults = .standard) {
        opensLobby = defaults.bool(forKey: "lobby")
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
    /// Everyone in the game or its lobby.
    private(set) var people: [Person] = []
    /// How each player looks at the table.
    private(set) var looks = SeatLooks()
    /// The shared table without its game. Nil until a dealer is found.
    private(set) var lobby: Lobby?
    private(set) var notice: Notice?
    /// The dealer's phone has gone quiet, so every timer is stopped.
    private(set) var isWaitingForDealer = false
    /// How the phones at this table are connected. Nil when not at one.
    private(set) var connection: Connection?
    var isShared: Bool { connection != nil }
    /// Whoever is first in line at the door, while someone can be let in.
    private(set) var visitor: Visit?
    let nearby = NearbyModel()
    /// The way from "Start a game" to an open table, or nil when not on it.
    var gathering: Gathering?
    /// Name and face, kept for next time.
    private(set) var profile: Profile?
    private(set) var secondsLeft: Int?
    /// How long the visible timer started with.
    private(set) var secondsTotal = 1
    private(set) var startError: String?
    /// The most who can play with this deck.
    private(set) var mostPlayers = RuleSet().players.upperBound

    let options: LaunchOptions
    private var deck: Deck?
    @ObservationIgnored private var shared: SharedTable?
    @ObservationIgnored private var link: SharePlayLink?
    @ObservationIgnored private var nearbyLink: NearbyLink?
    @ObservationIgnored private var nearbyPhones = 0
    @ObservationIgnored private var requests: [JoinRequest] = []
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var isActive = true
    #if DEBUG
    @ObservationIgnored private var journal = Journal()
    @ObservationIgnored private let opened = Date.now
    #endif

    enum Connection { case faceTime, nearby }

    enum Gathering { case choosingWhere, naming, calling }

    struct Lobby: Equatable {
        var isHost: Bool
        var hostName: String
        var canStart: Bool
        var capacity: Int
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
        do {
            guard let url = Bundle.main.url(forResource: "deck", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let deck = try Deck.load(from: url)
            self.deck = deck
            mostPlayers = min(mostPlayers, deck.seatsSupported(by: RuleSet()))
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
            if let shared, !isAsleep {
                shared.tick()
                refresh()
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func scenePhaseChanged(isActive: Bool, isInBackground: Bool) {
        self.isActive = isActive
        // A call banner or Control Center doesn't stop a shared game. Leaving the app does.
        let isBack = isAsleep && !isInBackground
        isAsleep = isInBackground
        if isBack {
            nearbyLink?.wake()
            nearby.wake()
        }
    }

    // MARK: Playing together

    /// Name and face first, if there are none yet.
    func gatherOnFaceTime() {
        nearby.stop()
        gathering = profile == nil ? .naming : .calling
    }

    func gatherInThisRoom() { nearby.begin(isHosting: true) }

    /// From looking for a friend's table to opening one.
    func gather() {
        nearby.stop()
        gathering = .choosingWhere
    }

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
        gathering = nil
        shared = SharedTable(
            phone: phone, profile: profile ?? Profile(id: Self.savedPlayerID, name: "Guest", face: nil),
            faces: Face.allCases.map(\.rawValue), deck: deck,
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

    /// Ends the game for everyone at the table. New friends can come in there.
    func backToLobby() { changeSharedTable { $0.backToLobby() } }

    private func changeSharedTable(_ change: (SharedTable) -> Void) {
        if let shared { change(shared) }
        refresh()
    }

    // MARK: Moves

    func ready() { play(.ready) }
    func place(_ card: Card) { play(.place(cardID: card.id)) }
    func takeBack(_ card: Card) { play(.takeBack(cardID: card.id)) }
    func lockIn() { play(.lockIn) }
    func voteFunniest(_ answer: AnswerID) { play(.voteFunniest(answer)) }
    func voteSaboteur(_ answer: AnswerID) { play(.voteSaboteur(answer)) }

    /// The screens only offer legal moves, so a refusal means time ran out mid-tap.
    private func play(_ action: PlayerAction) {
        shared?.act(action)
        refresh()
    }

    /// Publishes only real changes, so the screens don't redraw ten times a second.
    private func refresh() {
        guard let state = shared?.state else { return }
        let snapshot = state.snapshot, countdown = state.countdown
        show(table: snapshot?.table, view: snapshot?.hand)
        show(people: snapshot?.people ?? [])
        let newLobby = snapshot.map { lobby(from: $0, isHost: state.isDealer) }
        if newLobby != lobby { lobby = newLobby }
        if snapshot?.notice != notice { notice = snapshot?.notice }
        if state.isWaitingForDealer != isWaitingForDealer { isWaitingForDealer = state.isWaitingForDealer }
        answerDoor()
        let seconds = countdown.map { Int($0.remaining.rounded(.up)) }
        if seconds != secondsLeft { secondsLeft = seconds }
        let total = countdown.map { max(1, Int($0.total.rounded(.up))) } ?? 1
        if total != secondsTotal { secondsTotal = total }
    }

    private func lobby(from snapshot: Snapshot, isHost: Bool) -> Lobby {
        Lobby(
            isHost: isHost, hostName: snapshot.people.first(where: { $0.id == snapshot.host })?.name ?? "the host",
            canStart: snapshot.canStart, capacity: snapshot.capacity)
    }

    private func show(table newTable: PublicTable?, view newView: PlayerView?) {
        if newTable != table {
            table = newTable
            #if DEBUG
            if options.logs, let newTable {
                journal.note(newTable, at: Date.now.timeIntervalSince(opened)).forEach(Gallery.write)
            }
            #endif
        }
        if newView != view { view = newView }
    }

    private func show(people newPeople: [Person]) {
        guard newPeople != people else { return }
        people = newPeople
        looks = SeatLooks(people: newPeople)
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
