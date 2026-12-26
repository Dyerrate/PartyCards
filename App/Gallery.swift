#if DEBUG
import GameRules
import NearbyPlay
import SharedPlay
import StandIns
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

    @MainActor private static let deck = try! Deck.load(from: Bundle.main.url(forResource: "deck", withExtension: "json")!)

    @MainActor init(players: Int = 6, saboteur: PlayerID = "priya", seed: UInt64 = 7, round: Int = 1) {
        let people = Self.cast.prefix(players).map { Player(id: $0.name.lowercased(), name: $0.name) }
        var rules = RuleSet()
        rules.forcedSaboteur = saboteur
        let before = [500, 300, 200, 200, 500, 300, 300, 200]
        let saved = SavedGame(
            scores: round == 1 ? [:] : Dictionary(uniqueKeysWithValues: zip(people.map(\.id), before)), nextRound: round)
        engine = try! GameEngine(
            players: people, deck: Self.deck, rules: rules, clock: clock,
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

    /// The same moment, some seconds later.
    func later(_ seconds: TimeInterval) -> Rehearsal {
        clock.advance(by: seconds)
        return self
    }

    static func people(_ count: Int, away: [PlayerID: Person.Presence] = [:]) -> [Person] {
        cast.prefix(count).map { member in
            let id = member.name.lowercased()
            return person(id: id, name: member.name, face: member.face, presence: away[id] ?? .here)
        }
    }

    static func person(
        id: PlayerID, name: String, face: Face, presence: Person.Presence = .here, place: Person.Place = .seated
    ) -> Person {
        Person(id: id, name: name, face: face.rawValue, presence: presence, place: place)
    }
}

@MainActor
enum Gallery {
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
            lobby: .init(isHost: true, hostName: "Sam", canStart: true, capacity: 8),
            connection: .nearby)
        change(&pose)
        return Posed(model: model(pose)) { LobbyScreen(model: $0) }
    }

    private static func alone(_ pose: inout GameModel.Pose) {
        pose.people = Rehearsal.people(1)
        pose.lobby = .init(isHost: true, hostName: "Sam", canStart: false, capacity: 8)
    }

    private static func building(players: Int = 6, saboteur: PlayerID = "priya") -> Rehearsal {
        Rehearsal(players: players, saboteur: saboteur).played(to: .build) { $0.seats.count(where: \.isReady) == min(2, players - 2) }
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
            Rehearsal(players: players, seed: $0).played(to: .reveal) { $0.answers.count >= 2 || $0.answers.count == $0.answerCount }
        }
    }

    private static func unmasking(escaped: Bool, players: Int = 6, saboteur: PlayerID = "priya", round: Int = 3) -> Rehearsal {
        Rehearsal.first(where: { $0.table.result?.saboteurEscaped == escaped }) {
            Rehearsal(players: players, saboteur: saboteur, seed: $0, round: round).played(to: .unmask)
        }
    }

    /// The points of a round that went a certain way for you.
    private static func scoring(where isWanted: (PointsEarned) -> Bool) -> Rehearsal {
        Rehearsal.first(where: { $0.table.result?.points[Rehearsal.me].map(isWanted) ?? false }) {
            Rehearsal(seed: $0, round: 3).played(to: .unmask)
        }
        .later(6)
    }

    private static func finishing(winners: Int, players: Int = 6, saboteur: PlayerID = "priya") -> Rehearsal {
        Rehearsal.first(where: { $0.table.winners.count == winners }) {
            Rehearsal(players: players, saboteur: saboteur, seed: $0, round: 6).played(to: .finished)
        }
    }

    // MARK: The list

    private static var arriving: [(name: String, view: () -> AnyView)] { [
        screen("home") { Posed(model: model(.init())) { HomeScreen(model: $0) } },
        screen("name-and-face") { Posed(model: model(.init())) { ProfileScreen(model: $0, onBack: {}) {} } },
        screen("name-and-face-taken") {
            Posed(model: model(.init(people: Rehearsal.people(4)))) { ProfileScreen(model: $0, onBack: {}) {} }
        },
        screen("where-is-everyone") { WhereScreen(onBack: {}, onRoom: {}, onFaceTime: {}) },
        screen("no-call-yet") { CallNotice(isOnCall: false, onBack: {}, onRoom: {}) },
        screen("already-on-a-call") { CallNotice(isOnCall: true, onBack: {}, onRoom: {}) },
        screen("invite-nearby") { lobby { alone(&$0) } },
        screen("invite-facetime") {
            lobby {
                alone(&$0)
                $0.connection = .faceTime
            }
        },
        screen("invite-someone-wants-in") {
            lobby {
                alone(&$0)
                $0.visitor = visit
            }
        },
        screen("lobby-2-players") { lobby { $0.people = Rehearsal.people(2) } },
        screen("lobby-3-players") { lobby { $0.people = Rehearsal.people(3) } },
        screen("lobby-5-players") { lobby { _ in } },
        screen("lobby-8-players") {
            lobby {
                $0.people = Rehearsal.people(8)
                $0.connection = .faceTime
            }
        },
        screen("lobby-guest") { lobby { $0.lobby = .init(isHost: false, hostName: "Priya", canStart: true, capacity: 8) } },
        screen("lobby-guest-2-players") {
            lobby {
                $0.people = Rehearsal.people(2)
                $0.lobby = .init(isHost: false, hostName: "Priya", canStart: true, capacity: 8)
            }
        },
        screen("lobby-someone-wants-in") { lobby { $0.visitor = visit } },
        screen("how-to-play-1") { HowToPlayScreen(step: 0) },
        screen("how-to-play-2") { HowToPlayScreen(step: 1) },
        screen("how-to-play-3") { HowToPlayScreen(step: 2) },
        screen("how-to-play-4") { HowToPlayScreen(step: 3) },
        screen("how-to-play-5") { HowToPlayScreen(step: 4) },
        screen("how-to-play-6") { HowToPlayScreen(step: 5) {} },
        screen("settings") { SettingsScreen() },
        screen("credits") { SettingsScreen(showsCredits: true) },
    ] }

    private static var rounds: [(name: String, view: () -> AnyView)] { [
        screen("role-innocent") { game(Rehearsal()) },
        screen("role-saboteur") { game(Rehearsal(saboteur: "sam")) },
        screen("prompt") { game(Rehearsal().played(to: .prompt)) },
        screen("prompt-2-players") { game(Rehearsal(players: 2).played(to: .prompt)) },
        screen("prompt-last-round-2-players") { game(Rehearsal(players: 2, round: 6).played(to: .prompt)) },
        screen("prompt-last-round") { game(Rehearsal(round: 6).played(to: .prompt)) },
        screen("build-0-cards") { game(building()) },
        screen("build-1-card") { game(building().doing(placing(1))) },
        screen("build-2-cards") { game(building().doing(placing(2))) },
        screen("landscape-build-0-cards") { Sideways { game(building()) } },
        screen("landscape-build-2-cards") { Sideways { game(building().doing(placing(2))) } },
        screen("landscape-build-8-players") { Sideways { game(building(players: 8).doing(placing(3))) } },
        screen("landscape-build-played") { Sideways { game(building().doing(placing(1)).doing { _ in [.lockIn] }) } },
        screen("build-3-cards") { game(building().doing(placing(3))) },
        screen("build-2-players") { game(building(players: 2).doing(placing(2))) },
        screen("build-2-players-played") { game(building(players: 2).doing { placing(2)($0) + [.lockIn] }) },
        screen("build-3-players") { game(building(players: 3).doing(placing(1))) },
        screen("landscape-build-2-players") { Sideways { game(building(players: 2).doing(placing(2))) } },
        screen("landscape-build-3-players") { Sideways { game(building(players: 3).doing(placing(2))) } },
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
        screen("reveal-1-card-2-players") { game(revealing(1, players: 2)) },
        screen("reveal-3-cards-2-players") { game(revealing(3, players: 2)) },
        screen("reveal-3-cards-3-players") { game(revealing(3, players: 3)) },
        screen("vote-funniest-2-players") { game(voting(players: 2)) },
        screen("vote-saboteur-2-players") { game(voting(players: 2).doing(votingFunniest)) },
        screen("vote-funniest-3-players") { game(voting(players: 3)) },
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
        screen("unmask-2-players") { game(unmasking(escaped: false, players: 2)) },
        screen("unmask-2-players-you-were-it") { game(unmasking(escaped: false, players: 2, saboteur: "sam")) },
        screen("unmask-3-players") { game(unmasking(escaped: true, players: 3)) },
        screen("points-you-caught-them") { game(scoring { $0.spotting > 0 }) },
        screen("points-you-guessed-wrong") { game(scoring { $0.spotting == 0 && $0.funny > 0 }) },
        screen("points-nothing") { game(scoring { $0.total == 0 }) },
        screen("points-you-escaped") { game(unmasking(escaped: true, saboteur: "sam").later(6)) },
        screen("points-you-were-caught") { game(unmasking(escaped: false, saboteur: "sam").later(6)) },
        screen("points-last-round") { game(unmasking(escaped: false, round: 6).later(6)) },
        screen("points-2-players") { game(unmasking(escaped: false, players: 2).later(6)) },
        screen("points-2-players-you-were-it") { game(unmasking(escaped: false, players: 2, saboteur: "sam").later(6)) },
        screen("points-3-players") { game(unmasking(escaped: true, players: 3).later(6)) },
        screen("points-8-players") { game(unmasking(escaped: false, players: 8).later(6)) },
        screen("points-8-players-last-round-you-escaped") {
            game(unmasking(escaped: true, players: 8, saboteur: "sam", round: 6).later(6))
        },
        screen("points-watching") { game(unmasking(escaped: false).later(6), isWatching: true) },
        screen("unmask-someone-wants-in") { game(unmasking(escaped: false)) { $0.visitor = visit } },
        screen("final") { game(finishing(winners: 1)) },
        screen("final-2-players") { game(finishing(winners: 1, players: 2)) },
        screen("final-3-players") { game(finishing(winners: 1, players: 3)) },
        screen("final-tie-2-players") { game(finishing(winners: 2, players: 2, saboteur: "sam")) },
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
        screen("everyone-gone") {
            game(building(players: 2), people: Rehearsal.people(2, away: ["priya": .gone])) { $0.notice = .needPlayers }
        },
        screen("2-players-one-dropped-out") {
            game(building(players: 2).doing(placing(2)), people: Rehearsal.people(2, away: ["priya": .backSoon]))
        },
        screen("host-reconnecting-2-players") { game(building(players: 2)) { $0.isWaitingForDealer = true } },
        screen("watching-next-round") { watching(.nextRound, players: 6) },
        screen("watching-table-full") { watching(.tableFull, players: 8) },
        screen("leaving") { leaving(players: 6) },
        screen("leaving-2-players") { leaving(players: 2) },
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
            screen("nearby-permission-off") { NearbyDeniedScreen(onBack: {}, onFaceTime: {}) },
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
        Rehearsal(players: players, saboteur: saboteur).played(to: .vote) { $0.seats.count(where: \.isReady) == min(2, players - 1) }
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

    private static func leaving(players: Int) -> some View {
        let pose = GameModel.Pose(
            table: building(players: players).table, people: Rehearsal.people(players), connection: .faceTime)
        return Posed(model: model(pose)) { model in
            Stage { LeaveScreen(model: model, stageHeight: $0) {} }.background { Room() }
        }
    }

    static func write(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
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
            if name == "list" { Gallery.write(Gallery.names.joined(separator: "\n") + "\nEND") }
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
#endif
