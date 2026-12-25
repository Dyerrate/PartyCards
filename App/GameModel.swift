import Foundation
import GameRules
import LocalPlay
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

    init(defaults: UserDefaults = .standard) {
        seed = defaults.string(forKey: "seed").flatMap { UInt64($0) }
        saboteur = defaults.string(forKey: "saboteur")
        if let value = defaults.string(forKey: "speed").flatMap({ Double($0) }), value > 0 { speed = value }
        if let name = defaults.string(forKey: "deck") { deck = name }
        opensLobby = defaults.bool(forKey: "lobby")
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
    private(set) var isShared = false
    /// Name and face, kept for next time.
    private(set) var profile: Profile?
    private(set) var secondsLeft: Int?
    /// How long the visible timer started with.
    private(set) var secondsTotal = 1
    private(set) var startError: String?
    private(set) var opponentRange: ClosedRange<Int>?
    var opponents = 4

    private let options: LaunchOptions
    private var deck: Deck?
    @ObservationIgnored private var game: LocalGame?
    @ObservationIgnored private var clock: PausableClock
    @ObservationIgnored private var shared: SharedTable?
    @ObservationIgnored private var link: SharePlayLink?
    @ObservationIgnored private var isAsleep = false

    struct Lobby: Equatable {
        var fillsEmptySeats: Bool
        var canStart: Bool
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
        if options.opensLobby { openSharedTable(phone: "this", send: { _, _ in }) }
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
                opponents: opponents, deck: deck, rules: rules, clock: clock, random: random)
            startError = nil
            refresh()
        } catch {
            startError = "The game couldn’t start."
        }
    }

    /// Leaves the game, and the shared session if there is one.
    func quit() {
        link?.leave()
        link = nil
        closeTable()
    }

    private func closeTable() {
        game = nil
        shared = nil
        isShared = false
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
            if game != nil {
                game?.step()
                refresh()
            } else if let shared, !isAsleep {
                shared.tick()
                refresh()
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func scenePhaseChanged(isActive: Bool, isInBackground: Bool) {
        if isActive { clock.resume() } else { clock.pause() }
        // A call banner or Control Center doesn't stop a shared game. Leaving the app does.
        isAsleep = isInBackground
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
            link?.leave()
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
            closeTable()
            openSharedTable(phone: link!.phone, send: { [weak link] in link?.send($0, to: $1) })
            link?.join()
        }
    }

    private func openSharedTable(
        phone: String, send: @escaping (TableMessage, SharedTable.Destination) -> Void
    ) {
        guard let deck else { return }
        shared = SharedTable(
            phone: phone, profile: profile ?? Profile(id: Self.savedPlayerID, name: "Guest", face: nil),
            faces: Face.allCases.map(\.rawValue), deck: deck, clock: AlwaysOnClock(),
            random: SystemRandomNumberGenerator(), send: send)
        isShared = true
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
    func setFillsEmptySeats(_ fill: Bool) { changeSharedTable { $0.setFillsEmptySeats(fill) } }
    func backToLobby() { changeSharedTable { $0.backToLobby() } }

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
            let newLobby = snapshot.map { Lobby(fillsEmptySeats: $0.fillsEmptySeats, canStart: $0.canStart) }
            if newLobby != lobby { lobby = newLobby }
            if snapshot?.notice != notice { notice = snapshot?.notice }
            if state.isWaitingForDealer != isWaitingForDealer { isWaitingForDealer = state.isWaitingForDealer }
            countdown = state.countdown
        } else {
            return
        }
        let seconds = countdown.map { Int($0.remaining.rounded(.up)) }
        if seconds != secondsLeft { secondsLeft = seconds }
        let total = countdown.map { max(1, Int($0.total.rounded(.up))) } ?? 1
        if total != secondsTotal { secondsTotal = total }
    }

    private func show(table newTable: PublicTable?, view newView: PlayerView?) {
        if newTable != table { table = newTable }
        if newView != view { view = newView }
    }

    private func show(people newPeople: [Person], in table: PublicTable?) {
        if newPeople != people { people = newPeople }
        let newLooks = newPeople.isEmpty ? SeatLooks(seats: table?.seats ?? []) : SeatLooks(people: newPeople)
        if newLooks != looks { looks = newLooks }
    }
}

enum AppIdentity {
    /// Set by GAME_NAME in Config/Game.xcconfig.
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
    }
}
