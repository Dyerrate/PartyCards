#if DEBUG
import GameRules
import LocalPlay
import NearbyPlay
import SharedPlay
import SwiftUI

// Every screen in every state, with the same made-up people and cards each time. For checking
// the look without a connection. Open the list with `-gallery YES`, or one screen with
// `-screen build-2-cards`. None of this is in release builds.

/// A real game, played by simulated players up to the moment wanted.
private struct Rehearsal {
    static let me = "sam"
    private static let cast: [(name: String, face: Face)] = [
        ("Sam", .toad), ("Priya", .goose), ("Marcus", .mole), ("Dee", .possum), ("Jonah", .badger), ("Alex", .pig),
        ("Kit", .raccoon), ("Noor", .owl),
    ]

    private let clock = ManualClock()
    private(set) var engine: GameEngine
    private var actors: [SimulatedPlayer]
    private var random: RandomSource

    /// Eight players need the bigger placeholder deck.
    @MainActor private static let decks: [String: Deck] = Dictionary(uniqueKeysWithValues: ["deck", "placeholder-deck"].map {
        ($0, try! Deck.load(from: Bundle.main.url(forResource: $0, withExtension: "json")!))
    })

    @MainActor init(players: Int = 6, saboteur: PlayerID = "priya", seed: UInt64 = 7, round: Int = 1) {
        let people = Self.cast.prefix(players).map { Player(id: $0.name.lowercased(), name: $0.name) }
        var rules = RuleSet()
        rules.forcedSaboteur = saboteur
        let before = [500, 300, 200, 200, 500, 300, 300, 200]
        let saved = SavedGame(
            scores: round == 1 ? [:] : Dictionary(uniqueKeysWithValues: zip(people.map(\.id), before)), nextRound: round)
        engine = try! GameEngine(
            players: people, deck: Self.decks[players > 7 ? "placeholder-deck" : "deck"]!, rules: rules, clock: clock,
            random: SeededRandom(seed: seed), resuming: saved)
        actors = people.map { SimulatedPlayer(id: $0.id) }
        random = RandomSource(SeededRandom(seed: seed + 100))
    }

    var table: PublicTable { engine.publicTable }
    var view: PlayerView { try! engine.view(for: Self.me) }

    /// Plays on until `isThere`. Your own seat stops acting at `phase`.
    func played(to phase: Phase, until isThere: (PublicTable) -> Bool = { _ in true }) -> Rehearsal {
        var copy = self
        for _ in 0..<6000 {
            if copy.engine.phase == phase, isThere(copy.table) { break }
            copy.clock.advance(by: 0.1)
            copy.engine.advance()
            for index in copy.actors.indices {
                let id = copy.actors[index].id
                if id == Self.me, copy.engine.phase == phase { continue }
                guard let view = try? copy.engine.view(for: id) else { continue }
                for action in copy.actors[index].act(on: view, now: copy.clock.now, random: &copy.random) {
                    try? copy.engine.handle(action, from: id)
                }
            }
        }
        return copy
    }

    func doing(_ actions: (PlayerView) -> [PlayerAction]) -> Rehearsal {
        var copy = self
        for action in actions(view) { try? copy.engine.handle(action, from: Self.me) }
        return copy
    }

    /// The first game, by seed, that ends up as wanted.
    @MainActor static func first(where isWanted: (Rehearsal) -> Bool, _ make: (UInt64) -> Rehearsal) -> Rehearsal {
        for seed in UInt64(1)...60 {
            let game = make(seed)
            if isWanted(game) { return game }
        }
        return make(1)
    }

    static func people(_ count: Int, bots: Int = 0, away: [PlayerID: Person.Presence] = [:]) -> [Person] {
        cast.prefix(count).enumerated().map { index, member in
            let isBot = index >= count - bots, id = member.name.lowercased()
            return person(
                id: id, name: isBot ? "Bot \(member.face.rawValue.capitalized)" : member.name, face: member.face,
                isBot: isBot, presence: away[id] ?? .here)
        }
    }

    static func person(
        id: PlayerID, name: String, face: Face, isBot: Bool = false, presence: Person.Presence = .here,
        place: Person.Place = .seated
    ) -> Person {
        Person(id: id, name: name, face: face.rawValue, isSimulated: isBot, presence: presence, place: place)
    }
}

@MainActor
private enum Gallery {
    static let screens: [(name: String, view: () -> AnyView)] = arriving + rounds + interruptions + nearby
    static var names: [String] { screens.map(\.name) }

    private static func screen(_ name: String, @ViewBuilder _ view: @escaping () -> some View) -> (name: String, view: () -> AnyView) {
        (name, { AnyView(view()) })
    }

    private static func model(_ pose: GameModel.Pose) -> GameModel {
        let model = GameModel(options: LaunchOptions(defaults: UserDefaults(suiteName: "gallery")!))
        model.hold(pose)
        return model
    }

    // MARK: Building a moment

    private static func game(
        _ rehearsal: Rehearsal, people: [Person]? = nil, isWatching: Bool = false, change: (inout GameModel.Pose) -> Void = { _ in }
    ) -> some View {
        var pose = GameModel.Pose(
            table: rehearsal.table, view: isWatching ? nil : rehearsal.view,
            people: people ?? Rehearsal.people(rehearsal.table.seats.count), connection: .faceTime,
            countdown: rehearsal.engine.countdown)
        change(&pose)
        return Posed(model: model(pose)) { GameScreen(model: $0, table: $0.table!, hand: $0.view) }
    }

    private static func lobby(_ change: (inout GameModel.Pose) -> Void) -> some View {
        var pose = GameModel.Pose(
            people: Rehearsal.people(5),
            lobby: .init(isHost: true, hostName: "Sam", canStart: true, capacity: 8, bots: 0, mostBots: 3),
            connection: .nearby)
        change(&pose)
        return Posed(model: model(pose)) { LobbyScreen(model: $0) }
    }

    private static func building(players: Int = 6, saboteur: PlayerID = "priya") -> Rehearsal {
        Rehearsal(players: players, saboteur: saboteur).played(to: .build) { $0.seats.count(where: \.isReady) == 2 }
    }

    /// Cards that read as a sentence, with the planted one first if there is one.
    private static func placing(_ count: Int, planted: Bool = false) -> (PlayerView) -> [PlayerAction] {
        { view in
            let order: [CardType] = [.action, .thing, .twist]
            var cards = order.compactMap { type in view.hand.first { $0.type == type && $0 != view.markedCard } }
            if planted { cards.insert(view.markedCard, at: 0) }
            return cards.prefix(count).map { .place(cardID: $0.id) }
        }
    }

    private static func revealing(_ count: Int, players: Int = 6) -> Rehearsal {
        Rehearsal.first(where: { $0.table.answers.last?.cards.count == count }) {
            Rehearsal(players: players, seed: $0).played(to: .reveal) { $0.answers.count >= 2 }
        }
    }

    private static func unmasking(escaped: Bool, players: Int = 6, saboteur: PlayerID = "priya") -> Rehearsal {
        Rehearsal.first(where: { $0.table.result?.saboteurEscaped == escaped }) {
            Rehearsal(players: players, saboteur: saboteur, seed: $0, round: 3).played(to: .unmask)
        }
    }

    private static func finishing(winners: Int, players: Int = 6) -> Rehearsal {
        Rehearsal.first(where: { $0.table.winners.count == winners }) {
            Rehearsal(players: players, seed: $0, round: 6).played(to: .finished)
        }
    }

    // MARK: The list

    private static var arriving: [(name: String, view: () -> AnyView)] { [
        screen("home") { Posed(model: model(.init())) { HomeScreen(model: $0) } },
        screen("name-and-face") { Posed(model: model(.init())) { ProfileScreen(model: $0, onBack: {}) {} } },
        screen("name-and-face-taken") {
            Posed(model: model(.init(people: Rehearsal.people(4)))) { ProfileScreen(model: $0, onBack: {}) {} }
        },
        screen("lobby-facetime-host") {
            lobby {
                $0.people = Rehearsal.people(8)
                $0.connection = .faceTime
                $0.lobby = .init(isHost: true, hostName: "Sam", canStart: true, capacity: 8, bots: 0, mostBots: 0)
            }
        },
        screen("lobby-nearby-host") { lobby { _ in } },
        screen("lobby-two-phones-two-bots") {
            lobby {
                $0.people = Rehearsal.people(4, bots: 2)
                $0.lobby = .init(isHost: true, hostName: "Sam", canStart: true, capacity: 7, bots: 2, mostBots: 5)
            }
        },
        screen("lobby-too-few") {
            lobby {
                $0.people = Rehearsal.people(2)
                $0.lobby = .init(isHost: true, hostName: "Sam", canStart: false, capacity: 7, bots: 0, mostBots: 5)
            }
        },
        screen("lobby-guest") {
            lobby { $0.lobby = .init(isHost: false, hostName: "Priya", canStart: true, capacity: 8, bots: 0, mostBots: 3) }
        },
        screen("lobby-someone-wants-in") { lobby { $0.visitor = visit } },
        screen("how-to-play-1") { HowToPlayScreen(step: 0) },
        screen("how-to-play-2") { HowToPlayScreen(step: 1) },
        screen("how-to-play-3") { HowToPlayScreen(step: 2) },
        screen("how-to-play-4") { HowToPlayScreen(step: 3) },
        screen("settings") { SettingsScreen() },
        screen("credits") { SettingsScreen(showsCredits: true) },
    ] }

    private static var rounds: [(name: String, view: () -> AnyView)] { [
        screen("role-innocent") { game(Rehearsal()) },
        screen("role-saboteur") { game(Rehearsal(saboteur: "sam")) },
        screen("prompt") { game(Rehearsal().played(to: .prompt)) },
        screen("prompt-last-round") { game(Rehearsal(round: 6).played(to: .prompt)) },
        screen("build-0-cards") { game(building()) },
        screen("build-1-card") { game(building().doing(placing(1))) },
        screen("build-2-cards") { game(building().doing(placing(2))) },
        screen("landscape-build-0-cards") { Sideways { game(building()) } },
        screen("landscape-build-2-cards") { Sideways { game(building().doing(placing(2))) } },
        screen("landscape-build-8-players") { Sideways { game(building(players: 8).doing(placing(3))) } },
        screen("landscape-build-played") { Sideways { game(building().doing(placing(1)).doing { _ in [.lockIn] }) } },
        screen("build-3-cards") { game(building().doing(placing(3))) },
        screen("build-4-players") { game(building(players: 4).doing(placing(2))) },
        screen("build-5-players") { game(building(players: 5).doing(placing(2))) },
        screen("build-7-players") { game(building(players: 7).doing(placing(1))) },
        screen("build-8-players") { game(building(players: 8).doing(placing(1))) },
        screen("build-saboteur") { game(building(saboteur: "sam")) },
        screen("build-saboteur-planted-card-missing") { game(building(saboteur: "sam").doing(placing(2))) },
        screen("build-saboteur-planted-card-in") { game(building(saboteur: "sam").doing(placing(2, planted: true))) },
        screen("build-played") { game(building().doing { placing(2)($0) + [.lockIn] }) },
        screen("reveal-shuffle") { game(Rehearsal().played(to: .reveal)) },
        screen("reveal-1-card") { game(revealing(1)) },
        screen("reveal-2-cards") { game(revealing(2)) },
        screen("reveal-3-cards") { game(revealing(3)) },
        screen("reveal-3-cards-8-players") { game(revealing(3, players: 8)) },
        screen("vote-funniest") { game(voting()) },
        screen("vote-funniest-8-players") { game(voting(players: 8)) },
        screen("vote-saboteur-as-innocent") { game(voting().doing(votingFunniest)) },
        screen("vote-saboteur-as-saboteur") { game(voting(saboteur: "sam").doing(votingFunniest)) },
        screen("vote-done") {
            game(voting().doing(votingFunniest).doing { view in
                [.voteSaboteur(view.answers.first { $0.id != view.myAnswer }!.id)]
            })
        },
        screen("unmask-caught") { game(unmasking(escaped: false)) },
        screen("unmask-escaped") { game(unmasking(escaped: true)) },
        screen("unmask-you-escaped") { game(unmasking(escaped: true, saboteur: "sam")) },
        screen("unmask-8-players") { game(unmasking(escaped: false, players: 8)) },
        screen("unmask-solo-game") { game(unmasking(escaped: false)) { $0.connection = nil } },
        screen("unmask-someone-wants-in") { game(unmasking(escaped: false)) { $0.visitor = visit } },
        screen("final") { game(finishing(winners: 1)) },
        screen("final-tie") { game(finishing(winners: 2)) },
        screen("final-8-players") { game(finishing(winners: 1, players: 8)) },
    ] }

    private static var interruptions: [(name: String, view: () -> AnyView)] { [
        screen("covered-hand") { game(building()).environment(\.pretendsCapture, true) },
        screen("covered-role") { game(Rehearsal(saboteur: "sam")).environment(\.pretendsCapture, true) },
        screen("player-dropped-out") {
            game(building().doing(placing(2)), people: Rehearsal.people(6, away: ["marcus": .backSoon]))
        },
        screen("landscape-player-dropped-out") {
            Sideways { game(building().doing(placing(2)), people: Rehearsal.people(6, away: ["marcus": .backSoon])) }
        },
        screen("host-reconnecting") { game(building()) { $0.isWaitingForDealer = true } },
        screen("misdeal") { game(Rehearsal()) { $0.notice = .misdeal } },
        screen("too-few-players") {
            game(building(players: 5), people: Rehearsal.people(5, away: ["marcus": .gone, "jonah": .gone])) { $0.notice = .needPlayers }
        },
        screen("watching-next-round") { watching(.nextRound, players: 6) },
        screen("watching-table-full") { watching(.tableFull, players: 8) },
        screen("leaving") { leaving(.faceTime) },
        screen("leaving-solo-game") { leaving(nil) },
    ] }

    private static var nearby: [(name: String, view: () -> AnyView)] {
        let sam = Visitor(name: "Sam", face: "toad"), noor = Visitor(name: "Noor", face: "owl")
        func find(_ tables: [TableSign], _ hasLooked: Bool = false) -> some View {
            NearbyFindScreen(
                tables: tables.map { .init(id: $0.host.name, sign: $0) }, hasLookedAWhile: hasLooked, onBack: {}, onHost: {},
                onJoin: { _ in })
        }
        func knock(_ knock: NearbyModel.Knock) -> some View { NearbyKnockScreen(host: sam, knock: knock, onLeave: {}) }
        return [
            screen("nearby-permission-join") { NearbyAskScreen(isHosting: false, onBack: {}) {} },
            screen("nearby-permission-host") { NearbyAskScreen(isHosting: true, onBack: {}) {} },
            screen("nearby-permission-off") { NearbyDeniedScreen(onBack: {}) },
            screen("nearby-looking") { find([]) },
            screen("nearby-nothing-found") { find([], true) },
            screen("nearby-tables") {
                find([TableSign(host: sam, phones: 5, isBusy: false), TableSign(host: noor, phones: 8, isBusy: false)])
            },
            screen("nearby-connecting") { knock(.connecting) },
            screen("nearby-matching-number") { knock(.waiting("4821")) },
            screen("nearby-round-running") { knock(.busy) },
            screen("nearby-turned-away") { knock(.turnedAway) },
            screen("nearby-table-full") { knock(.full) },
            screen("nearby-host-lost") { knock(.lost) },
        ]
    }

    private static let visit = GameModel.Visit(id: UUID(), visitor: Visitor(name: "Kit", face: "raccoon"), code: "4821")

    private static func voting(players: Int = 6, saboteur: PlayerID = "priya") -> Rehearsal {
        Rehearsal(players: players, saboteur: saboteur).played(to: .vote) { $0.seats.count(where: \.isReady) == 2 }
    }

    private static func votingFunniest(_ view: PlayerView) -> [PlayerAction] {
        [.voteFunniest(view.answers.first { $0.id != view.myAnswer }!.id)]
    }

    private static func watching(_ place: Person.Place, players: Int) -> some View {
        let guest = Rehearsal.person(id: "zoe", name: "Zoe", face: .raccoon, place: place)
        return game(building(players: players), people: Rehearsal.people(players) + [guest], isWatching: true) {
            $0.profile = Profile(id: "zoe", name: "Zoe", face: "raccoon")
        }
    }

    private static func leaving(_ connection: GameModel.Connection?) -> some View {
        Posed(model: model(.init(people: Rehearsal.people(6), connection: connection))) { model in
            Stage { LeaveScreen(model: model, stageHeight: $0) {} }.background { Room() }
        }
    }
}

/// Holds on to the made-up model while its screen is up.
private struct Posed<Content: View>: View {
    @State var model: GameModel
    @ViewBuilder let content: (GameModel) -> Content
    @State private var showsAnyway = false

    var body: some View {
        content(model).environment(\.seatLooks, model.looks).environment(\.captureOverride, $showsAnyway)
    }
}

struct GalleryScreen: View {
    let name: String
    @State private var view: AnyView?

    var body: some View {
        Group {
            if let view { view } else { Text("There is no screen called \(name).") }
        }
        .environment(\.colorScheme, .light)
        .onAppear {
            if name == "list" { Journal.write(Gallery.names.joined(separator: "\n") + "\nEND") }
            if view == nil { view = Gallery.screens.first { $0.name == name }?.view() }
        }
    }
}

/// Turns the phone on its side, for the screens that can lie down.
private struct Sideways<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content.task {
            try? await Task.sleep(for: .milliseconds(400))
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
        }
    }
}

struct GalleryList: View {
    @State private var open: String?

    var body: some View {
        if let open {
            GalleryScreen(name: open)
                .id(open)
                // Out of the way of the design, and big enough to hit.
                .overlay(alignment: .top) { Button("List") { self.open = nil }.font(.caption2).buttonStyle(.bordered) }
        } else {
            List(Gallery.names, id: \.self) { name in Button(name) { open = name } }
        }
    }
}

// MARK: A game that plays itself

/// Plays the person's own seat.
struct StandIn {
    private var player = SimulatedPlayer(id: LocalGame.human)
    private var random: RandomSource
    private var waiting: [PlayerAction] = []

    init(seed: UInt64) { random = RandomSource(SeededRandom(seed: seed)) }

    /// One action at a time, so each can be seen.
    mutating func next(on view: PlayerView, now: TimeInterval) -> PlayerAction? {
        waiting += player.act(on: view, now: now, random: &random)
        return waiting.isEmpty ? nil : waiting.removeFirst()
    }
}

/// Prints how a game went, for comparing with the rules.
struct Journal {
    private let start = Date.now
    private var last = ""

    mutating func note(_ table: PublicTable) {
        let moment = "round \(table.round) \(table.phase.rawValue)"
        guard moment != last else { return }
        last = moment
        Self.write(String(format: "%7.1f  %@", Date.now.timeIntervalSince(start), moment))
        if table.phase == .prompt { Self.write("         prompt: \(table.prompt.text)") }
        guard table.phase == .unmask, let result = table.result else { return }
        for answer in table.answers {
            let author = result.authors[answer.id].map(table.name) ?? "?"
            Self.write(
                "         answer \(answer.id + 1) by \(author): \(answer.cards.map(\.text).joined(separator: " + ")); "
                    + "funniest votes \(result.funnyVotes[answer.id] ?? 0)")
        }
        Self.write(
            "         saboteur \(table.name(result.saboteur)), planted \(result.plantedCard.text), "
                + "caught by [\(result.spottedBy.map(table.name).joined(separator: ", "))], escaped \(result.saboteurEscaped)")
        for seat in table.seats {
            let points = result.points[seat.id] ?? PointsEarned()
            Self.write(
                "         \(seat.player.name): +\(points.total) (funny \(points.funny), spotting \(points.spotting), "
                    + "escaping \(points.escaping)), total \(seat.score)")
        }
    }

    static func write(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
}
#endif
