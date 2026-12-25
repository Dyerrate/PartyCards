import Foundation
import GameRules
import LocalPlay
import Observation

/// Settings for testing, passed as launch arguments, for example `-seed 42 -saboteur you`.
struct LaunchOptions {
    var seed: UInt64?
    var saboteur: PlayerID?
    var speed = 1.0
    var deck = "deck"

    init(defaults: UserDefaults = .standard) {
        seed = defaults.string(forKey: "seed").flatMap { UInt64($0) }
        saboteur = defaults.string(forKey: "saboteur")
        if let value = defaults.string(forKey: "speed").flatMap({ Double($0) }), value > 0 { speed = value }
        if let name = defaults.string(forKey: "deck") { deck = name }
    }
}

@MainActor @Observable
final class GameModel {
    private(set) var view: PlayerView?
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

    func quit() {
        game = nil
        view = nil
        secondsLeft = nil
    }

    /// Keeps the game moving for as long as the game screen is showing.
    func run() async {
        while !Task.isCancelled, game != nil {
            game?.step()
            refresh()
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func setPaused(_ paused: Bool) {
        if paused { clock.pause() } else { clock.resume() }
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
        try? game?.play(action)
        refresh()
    }

    /// Publishes only real changes, so the screens don't redraw ten times a second.
    private func refresh() {
        guard let game else { return }
        let newView = game.view
        if newView != view { view = newView }
        let countdown = game.countdown
        let seconds = countdown.map { Int($0.remaining.rounded(.up)) }
        if seconds != secondsLeft { secondsLeft = seconds }
        let total = countdown.map { max(1, Int($0.total.rounded(.up))) } ?? 1
        if total != secondsTotal { secondsTotal = total }
    }
}

enum AppIdentity {
    /// Set by GAME_NAME in Config/Game.xcconfig.
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
    }
}
