import Foundation
import Testing
@testable import GameRules

@Suite struct SaboteurAndBuildTests {
    @Test func everyHandHasOneMarkedCardAndTheSaboteursIsPlanted() throws {
        for seed in 0..<50 {
            let game = try Harness(seed: UInt64(seed))
            #expect(game.engine.round.markedCards.count == 4)
            for id in game.ids { #expect(try game.view(id).hand.contains(game.view(id).markedCard)) }
            #expect(try game.view(game.saboteur).requiredCard == game.engine.round.plantedCard)
            #expect(try game.view(game.honest[0]).requiredCard == nil)
        }
    }

    private func saboteurs(rules: RuleSet) throws -> [[PlayerID]] {
        try (0..<60).map { seed in
            var game = try Harness(seed: UInt64(seed), rules: rules)
            var picked: [PlayerID] = []
            while game.engine.phase != .finished {
                if game.engine.phase == .role { picked.append(game.saboteur) }
                game.timeOut()
            }
            return picked
        }
    }

    @Test func anyoneCanBeSaboteurIncludingTwiceRunning() throws {
        let games = try saboteurs(rules: RuleSet())
        #expect(Set(games.flatMap { $0 }) == ["P0", "P1", "P2", "P3"])
        #expect(games.contains { zip($0, $0.dropFirst()).contains { $0 == $1 } })
    }

    @Test func repeatsCanBeSwitchedOff() throws {
        var rules = RuleSet()
        rules.saboteurMayRepeat = false
        #expect(try saboteurs(rules: rules).allSatisfy { !zip($0, $0.dropFirst()).contains { $0 == $1 } })
    }

    @Test func saboteurCannotLockInWithoutThePlantedCard() throws {
        var game = try Harness()
        game.run(to: .build)
        let id = game.saboteur, planted = game.engine.round.plantedCard
        let other = try game.view(id).hand.first { $0 != planted }!
        try game.engine.handle(.place(cardID: other.id), from: id)
        #expect(throws: RuleViolation.mustPlayPlantedCard) { try game.engine.handle(.lockIn, from: id) }
        try game.engine.handle(.place(cardID: planted.id), from: id)
        try game.engine.handle(.lockIn, from: id)
        #expect(try game.view(id).isLockedIn)
    }

    @Test func harmlessCardDoesNotHaveToBePlayed() throws {
        var game = try Harness()
        game.run(to: .build)
        let id = game.honest[0]
        let other = try game.view(id).hand.first { $0 != game.engine.round.markedCards[id] }!
        try game.engine.handle(.place(cardID: other.id), from: id)
        try game.engine.handle(.lockIn, from: id)
        #expect(try game.view(id).isLockedIn)
    }

    @Test func answersAreOneToThreeCards() throws {
        var game = try Harness()
        game.run(to: .build)
        let id = game.honest[0]
        #expect(throws: RuleViolation.notEnoughCards) { try game.engine.handle(.lockIn, from: id) }
        let hand = try game.view(id).hand
        for card in hand.prefix(3) { try game.engine.handle(.place(cardID: card.id), from: id) }
        #expect(throws: RuleViolation.tooManyCards) {
            try game.engine.handle(.place(cardID: hand[3].id), from: id)
        }
        #expect(try game.view(id).onTable == Array(hand.prefix(3)))
    }

    @Test func cardsCanBeTakenBackUntilLockedIn() throws {
        var game = try Harness()
        game.run(to: .build)
        let id = game.honest[0]
        let hand = try game.view(id).hand
        try game.engine.handle(.place(cardID: hand[0].id), from: id)
        try game.engine.handle(.takeBack(cardID: hand[0].id), from: id)
        #expect(try Set(game.view(id).hand) == Set(hand))
        try game.engine.handle(.place(cardID: hand[1].id), from: id)
        try game.engine.handle(.lockIn, from: id)
        #expect(throws: RuleViolation.alreadyLockedIn) {
            try game.engine.handle(.takeBack(cardID: hand[1].id), from: id)
        }
    }

    @Test func rejectsCardsThePlayerDoesNotHold() throws {
        var game = try Harness()
        game.run(to: .build)
        let theirs = try game.view("P1").hand[0]
        #expect(throws: RuleViolation.cardNotInHand) {
            try game.engine.handle(.place(cardID: theirs.id), from: "P0")
        }
        #expect(throws: RuleViolation.unknownPlayer) { try game.engine.handle(.lockIn, from: "nobody") }
    }

    @Test func buildEndsAsSoonAsEveryoneLocksIn() throws {
        var game = try Harness()
        game.run(to: .build)
        for id in game.ids {
            let card = id == game.saboteur ? game.engine.round.plantedCard : try game.view(id).hand[0]
            try game.engine.handle(.place(cardID: card.id), from: id)
            try game.engine.handle(.lockIn, from: id)
        }
        #expect(game.engine.phase == .reveal)
    }

    @Test func timeoutPlaysOneRandomCardAndThePlantedCardForTheSaboteur() throws {
        for seed in 0..<20 {
            var game = try Harness(seed: UInt64(seed))
            game.run(to: .reveal)
            for submission in game.engine.round.submissions {
                #expect(submission.cards.count == 1)
                if submission.author == game.saboteur {
                    #expect(submission.cards == [game.engine.round.plantedCard])
                }
            }
        }
    }

    @Test func forcedSaboteurHoldsEveryRound() throws {
        var rules = RuleSet()
        rules.forcedSaboteur = "P2"
        #expect(try saboteurs(rules: rules).allSatisfy { $0 == Array(repeating: "P2", count: 6) })
        rules.forcedSaboteur = "nobody"
        #expect(throws: SetupError.unknownForcedSaboteur) { try Harness(rules: rules) }
    }

    @Test func timeoutReturnsUnlockedCardsAndPlaysOne() throws {
        for seed in 0..<20 {
            var game = try Harness(seed: UInt64(seed))
            game.run(to: .build)
            for id in game.ids {
                for card in try game.view(id).hand.prefix(3) {
                    try game.engine.handle(.place(cardID: card.id), from: id)
                }
            }
            game.run(to: .reveal)
            for submission in game.engine.round.submissions {
                #expect(submission.cards.count == 1)
                #expect(game.engine.hands[submission.author]!.count == 6)
                if submission.author == game.saboteur {
                    #expect(submission.cards == [game.engine.round.plantedCard])
                }
            }
        }
    }

    private var keepingCards: RuleSet {
        var rules = RuleSet()
        rules.timeoutPlaysCardsOnTable = true
        return rules
    }

    @Test func timeoutCanKeepCardsAlreadyOnTheTable() throws {
        var game = try Harness(rules: keepingCards)
        game.run(to: .build)
        let id = game.honest[0]
        let cards = Array(try game.view(id).hand.prefix(2))
        for card in cards { try game.engine.handle(.place(cardID: card.id), from: id) }
        game.run(to: .reveal)
        #expect(game.engine.round.submissions.first { $0.author == id }?.cards == cards)
    }

    @Test(arguments: 1...3) func timeoutCanAddThePlantedCardToTheSaboteursTable(placed: Int) throws {
        var game = try Harness(rules: keepingCards)
        game.run(to: .build)
        let id = game.saboteur, planted = game.engine.round.plantedCard
        for card in try game.view(id).hand.filter({ $0 != planted }).prefix(placed) {
            try game.engine.handle(.place(cardID: card.id), from: id)
        }
        game.run(to: .reveal)
        let answer = game.engine.round.submissions.first { $0.author == id }!.cards
        #expect(answer.contains(planted))
        #expect(answer.count == min(3, placed + 1))
        #expect(game.engine.hands[id]!.count + answer.count == 7)
    }
}
