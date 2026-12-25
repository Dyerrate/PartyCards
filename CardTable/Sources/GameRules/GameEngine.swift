import Foundation

/// The host's copy of a game. It holds every secret; players only ever get `view(for:)`.
///
/// Call `advance()` regularly: it ends a phase when its time is up.
public struct GameEngine {
    public let rules: RuleSet
    public let players: [Player]
    public private(set) var phase: Phase = .role
    public private(set) var scores: [PlayerID: Int]

    private let clock: any GameClock
    private var random: RandomSource
    private var phaseStart: TimeInterval

    private var drawPiles: [CardType: [Card]]
    private var discards: [CardType: [Card]] = [:]
    private let allPrompts: [Prompt]
    private var promptPile: [Prompt] = []
    private var bestAnswer: BestAnswer?

    // Visible to tests, never to players.
    private(set) var hands: [PlayerID: [Card]] = [:]
    private(set) var round: Round

    struct Round {
        struct Submission {
            let id: AnswerID
            let author: PlayerID
            let cards: [Card]
        }

        let number: Int
        let prompt: Prompt
        let saboteur: PlayerID
        /// One card per hand. The saboteur's is the planted card.
        let markedCards: [PlayerID: Card]
        var plantedCard: Card { markedCards[saboteur]! }
        var ready: Set<PlayerID> = []
        var onTable: [PlayerID: [Card]] = [:]
        var lockedIn: Set<PlayerID> = []
        var submissions: [Submission] = []
        var funniestVotes: [PlayerID: AnswerID] = [:]
        var saboteurVotes: [PlayerID: AnswerID] = [:]
        var result: RoundResult?

        func hasVoted(_ id: PlayerID) -> Bool {
            funniestVotes[id] != nil && saboteurVotes[id] != nil
        }
    }

    // MARK: Setup

    public init(
        players: [Player],
        deck: Deck,
        rules: RuleSet = RuleSet(),
        clock: any GameClock,
        random: any RandomNumberGenerator
    ) throws {
        guard rules.players.contains(players.count) else {
            throw SetupError.playerCount(allowed: rules.players)
        }
        if let forced = rules.forcedSaboteur, !players.contains(where: { $0.id == forced }) {
            throw SetupError.unknownForcedSaboteur
        }
        guard Set(players.map(\.id)).count == players.count else { throw SetupError.duplicatePlayers }
        guard !deck.prompts.isEmpty else { throw SetupError.noPrompts }
        for type in CardType.allCases {
            let needed = players.count * rules.hand[type, default: 0]
            guard deck.cards.count(where: { $0.type == type }) >= needed else {
                throw SetupError.notEnoughCards(type)
            }
        }

        var random = RandomSource(random)
        var piles: [CardType: [Card]] = [:]
        for type in CardType.allCases {
            piles[type] = deck.cards.filter { $0.type == type }.shuffled(using: &random)
        }
        var hands: [PlayerID: [Card]] = [:]
        for player in players {
            for type in CardType.allCases {
                let count = rules.hand[type, default: 0]
                hands[player.id, default: []] += piles[type]!.suffix(count)
                piles[type]!.removeLast(count)
            }
        }
        var prompts = deck.prompts.shuffled(using: &random)

        self.rules = rules
        self.players = players
        self.clock = clock
        self.phaseStart = clock.now
        self.scores = Dictionary(uniqueKeysWithValues: players.map { ($0.id, 0) })
        self.allPrompts = deck.prompts
        self.drawPiles = piles
        self.hands = hands
        self.round = Self.makeRound(
            1, prompt: prompts.removeLast(), players: players,
            candidates: Self.candidates(from: players, after: nil, rules: rules),
            hands: hands, random: &random)
        self.promptPile = prompts
        self.random = random
    }

    private static func candidates(from players: [Player], after last: PlayerID?, rules: RuleSet) -> [Player] {
        if let forced = rules.forcedSaboteur { return players.filter { $0.id == forced } }
        return rules.saboteurMayRepeat ? players : players.filter { $0.id != last }
    }

    private static func makeRound(
        _ number: Int, prompt: Prompt, players: [Player], candidates: [Player],
        hands: [PlayerID: [Card]], random: inout RandomSource
    ) -> Round {
        let saboteur = candidates.randomElement(using: &random)!.id
        var marked: [PlayerID: Card] = [:]
        for player in players { marked[player.id] = hands[player.id]!.randomElement(using: &random)! }
        return Round(number: number, prompt: prompt, saboteur: saboteur, markedCards: marked)
    }

    // MARK: Time

    /// Seconds left in this phase, or nil once the game is over.
    public var timeRemaining: TimeInterval? {
        rules.duration(of: phase, playerCount: players.count).map { max(0, phaseStart + $0 - clock.now) }
    }

    /// What the on-screen timer shows. During the reveal it restarts for each answer.
    public var countdown: Countdown? {
        guard let left = timeRemaining else { return nil }
        guard phase == .reveal else {
            return Countdown(
                remaining: left, total: rules.duration(of: phase, playerCount: players.count)!)
        }
        let each = rules.revealTimePerAnswer
        // Full while the answers are being gathered.
        let stillToCome = players.count - max(1, revealedCount)
        return Countdown(remaining: min(each, max(0, left - Double(stillToCome) * each)), total: each)
    }

    /// Ends the current phase if its time is up. Moves at most one phase per call, so a
    /// long gap between calls never skips something a player should have seen.
    public mutating func advance() {
        if let left = timeRemaining, left <= 0 { endPhase() }
    }

    /// Ends the unmask early. The other phases end by themselves or when everyone has acted.
    public mutating func skipWait() throws {
        guard phase == .unmask else { throw RuleViolation.wrongPhase }
        endPhase()
    }

    private mutating func endPhase() {
        switch phase {
        case .role: enter(.prompt)
        case .prompt: enter(.build)
        case .build: collectAnswers(); enter(.reveal)
        case .reveal: enter(.vote)
        case .vote: scoreRound(); refillHands(); enter(.unmask)
        case .unmask:
            if round.number == rules.rounds {
                enter(.finished)
            } else {
                startNextRound()
                enter(.role)
            }
        case .finished: break
        }
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        phaseStart = clock.now
    }

    // MARK: Actions

    public mutating func handle(_ action: PlayerAction, from player: PlayerID) throws {
        guard scores[player] != nil else { throw RuleViolation.unknownPlayer }
        switch action {
        case .ready:
            guard phase == .role else { throw RuleViolation.wrongPhase }
            round.ready.insert(player)
            if round.ready.count == players.count { endPhase() }
        case .place(let id): try place(id, for: player)
        case .takeBack(let id): try takeBack(id, for: player)
        case .lockIn: try lockIn(player)
        case .voteFunniest(let id):
            try checkVote(id, by: player)
            round.funniestVotes[player] = id
            endVoteIfComplete()
        case .voteSaboteur(let id):
            try checkVote(id, by: player)
            round.saboteurVotes[player] = id
            endVoteIfComplete()
        }
    }

    private func checkBuilding(_ player: PlayerID) throws {
        guard phase == .build else { throw RuleViolation.wrongPhase }
        guard !round.lockedIn.contains(player) else { throw RuleViolation.alreadyLockedIn }
    }

    private mutating func place(_ cardID: String, for player: PlayerID) throws {
        try checkBuilding(player)
        guard let index = hands[player]!.firstIndex(where: { $0.id == cardID }) else {
            throw RuleViolation.cardNotInHand
        }
        guard round.onTable[player, default: []].count < rules.cardsPerAnswer.upperBound else {
            throw RuleViolation.tooManyCards
        }
        round.onTable[player, default: []].append(hands[player]!.remove(at: index))
    }

    private mutating func takeBack(_ cardID: String, for player: PlayerID) throws {
        try checkBuilding(player)
        guard let index = round.onTable[player]?.firstIndex(where: { $0.id == cardID }) else {
            throw RuleViolation.cardNotOnTable
        }
        hands[player]!.append(round.onTable[player]!.remove(at: index))
    }

    private mutating func lockIn(_ player: PlayerID) throws {
        try checkBuilding(player)
        let cards = round.onTable[player, default: []]
        guard cards.count >= rules.cardsPerAnswer.lowerBound else { throw RuleViolation.notEnoughCards }
        if player == round.saboteur, !cards.contains(round.plantedCard) {
            throw RuleViolation.mustPlayPlantedCard
        }
        round.lockedIn.insert(player)
        if round.lockedIn.count == players.count { endPhase() }
    }

    private func checkVote(_ id: AnswerID, by player: PlayerID) throws {
        guard phase == .vote else { throw RuleViolation.wrongPhase }
        guard let answer = round.submissions.first(where: { $0.id == id }) else {
            throw RuleViolation.noSuchAnswer
        }
        guard answer.author != player else { throw RuleViolation.cannotPickOwnAnswer }
    }

    private mutating func endVoteIfComplete() {
        if players.allSatisfy({ round.hasVoted($0.id) }) { endPhase() }
    }

    // MARK: Between phases

    private mutating func collectAnswers() {
        for player in players where !round.lockedIn.contains(player.id) {
            fillInUnfinishedAnswer(for: player.id)
        }
        let order = players.map(\.id).shuffled(using: &random)
        round.submissions = order.enumerated().map { index, author in
            .init(id: index, author: author, cards: round.onTable[author]!)
        }
    }

    /// The build timer ran out. Cards already on the table are played, or one random card if
    /// there are none. The planted card always goes in, replacing the last of three.
    private mutating func fillInUnfinishedAnswer(for player: PlayerID) {
        var cards = round.onTable[player, default: []]
        if !rules.timeoutPlaysCardsOnTable {
            hands[player]! += cards
            cards = []
        }
        if player == round.saboteur {
            guard !cards.contains(round.plantedCard) else { return }
            if cards.count == rules.cardsPerAnswer.upperBound {
                hands[player]!.append(cards.removeLast())
            }
            hands[player]!.removeAll { $0 == round.plantedCard }
            cards.append(round.plantedCard)
        } else if cards.isEmpty {
            let index = hands[player]!.indices.randomElement(using: &random)!
            cards = [hands[player]!.remove(at: index)]
        }
        round.onTable[player] = cards
    }

    private mutating func scoreRound() {
        let authors = Dictionary(uniqueKeysWithValues: round.submissions.map { ($0.id, $0.author) })
        let multiplier = rules.multiplier(forRound: round.number)
        var points = Dictionary(uniqueKeysWithValues: players.map { ($0.id, PointsEarned()) })
        var funnyVotes: [AnswerID: Int] = [:]

        for answer in round.funniestVotes.values {
            funnyVotes[answer, default: 0] += 1
            points[authors[answer]!]!.funny += rules.pointsPerFunnyVote * multiplier
        }

        // The saboteur can't pick their own answer, so their vote never matches: it is a decoy.
        var spotters: [PlayerID] = []
        for player in players.map(\.id) {
            guard let pick = round.saboteurVotes[player], authors[pick] == round.saboteur else { continue }
            spotters.append(player)
            points[player]!.spotting = rules.pointsForSpotting * multiplier
        }
        let escaped = rules.saboteurEscapes(caughtBy: spotters.count, playerCount: players.count)
        if escaped { points[round.saboteur]!.escaping = rules.pointsForEscaping * multiplier }

        for submission in round.submissions {
            let votes = funnyVotes[submission.id, default: 0]
            if votes > (bestAnswer?.votes ?? 0) {
                bestAnswer = BestAnswer(
                    prompt: round.prompt, cards: submission.cards, author: submission.author, votes: votes)
            }
        }

        for (player, earned) in points { scores[player]! += earned.total }
        round.result = RoundResult(
            round: round.number, saboteur: round.saboteur, plantedCard: round.plantedCard,
            saboteurEscaped: escaped, spottedBy: spotters, authors: authors,
            funnyVotes: funnyVotes, points: points)
    }

    /// Replaces each played card with one of the same type.
    private mutating func refillHands() {
        for submission in round.submissions {
            for card in submission.cards { discards[card.type, default: []].append(card) }
        }
        for player in players {
            for type in CardType.allCases {
                while hands[player.id]!.count(where: { $0.type == type }) < rules.hand[type, default: 0] {
                    hands[player.id]!.append(draw(type))
                }
            }
        }
    }

    /// Setup checked that the deck covers every hand, so a card is always available.
    private mutating func draw(_ type: CardType) -> Card {
        if drawPiles[type]!.isEmpty {
            drawPiles[type] = discards[type, default: []].shuffled(using: &random)
            discards[type] = []
        }
        return drawPiles[type]!.removeLast()
    }

    private mutating func startNextRound() {
        if promptPile.isEmpty { promptPile = allPrompts.shuffled(using: &random) }
        let candidates = Self.candidates(from: players, after: round.saboteur, rules: rules)
        round = Self.makeRound(
            round.number + 1, prompt: promptPile.removeLast(), players: players, candidates: candidates,
            hands: hands, random: &random)
    }

    // MARK: What players see

    private var revealedCount: Int {
        switch phase {
        case .role, .prompt, .build: return 0
        case .reveal:
            // The tiny nudge keeps rounding from holding a card back at an exact boundary.
            let sinceFirst = clock.now - phaseStart - rules.gatherTime + 1e-6
            guard sinceFirst >= 0 else { return 0 }
            return min(players.count, Int(sinceFirst / rules.revealTimePerAnswer) + 1)
        case .vote, .unmask, .finished: return players.count
        }
    }

    private var winners: [PlayerID] {
        guard phase == .finished, let best = scores.values.max() else { return [] }
        return players.map(\.id).filter { scores[$0] == best }
    }

    private func isReady(_ player: PlayerID) -> Bool {
        switch phase {
        case .role: round.ready.contains(player)
        case .build: round.lockedIn.contains(player)
        case .vote: round.hasVoted(player)
        default: false
        }
    }

    /// What anyone may see, including people who are only watching.
    public var publicTable: PublicTable {
        PublicTable(
            phase: phase,
            round: round.number,
            rounds: rules.rounds,
            pointsMultiplier: rules.multiplier(forRound: round.number),
            prompt: round.prompt,
            seats: players.map { .init(player: $0, score: scores[$0.id]!, isReady: isReady($0.id)) },
            answers: round.submissions.prefix(revealedCount).map { Answer(id: $0.id, cards: $0.cards) },
            answerCount: players.count,
            result: phase == .unmask || phase == .finished ? round.result : nil,
            winners: winners,
            bestAnswer: phase == .finished ? bestAnswer : nil)
    }

    public func view(for player: PlayerID) throws -> PlayerView {
        guard let hand = hands[player] else { throw RuleViolation.unknownPlayer }
        return PlayerView(
            table: publicTable,
            me: player,
            hand: CardType.allCases.flatMap { type in hand.filter { $0.type == type } },
            onTable: round.onTable[player, default: []],
            isLockedIn: round.lockedIn.contains(player),
            isSaboteur: player == round.saboteur,
            markedCard: round.markedCards[player]!,
            myAnswer: round.submissions.first { $0.author == player }?.id,
            myFunniestVote: round.funniestVotes[player],
            mySaboteurVote: round.saboteurVotes[player])
    }
}
