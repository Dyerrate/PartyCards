import Foundation
import Testing
@testable import GameRules

@Suite struct VotingAndScoringTests {
    @Test func funnyVotesAreWorth100Each() throws {
        var game = try Harness()
        game.run(to: .vote)
        let h = game.honest
        try game.vote(h[1], funniest: h[0])
        try game.vote(h[2], funniest: h[0])
        try game.vote(h[0], funniest: game.saboteur)
        game.timeOut()
        let points = try game.view("P0").result!.points
        #expect(points[h[0]] == PointsEarned(funny: 200))
        #expect(points[game.saboteur]?.funny == 100)
        #expect(try game.view("P0").result?.funnyVotes[game.answer(by: h[0])] == 2)
    }

    @Test func spottingTheSaboteurIsWorth100() throws {
        var game = try Harness()
        game.run(to: .vote)
        let h = game.honest
        try game.vote(h[0], saboteur: game.saboteur)
        try game.vote(h[1], saboteur: h[0])
        game.timeOut()
        let result = try game.view("P0").result!
        #expect(result.points[h[0]] == PointsEarned(spotting: 100))
        #expect(result.points[h[1]] == PointsEarned())
        #expect(result.spottedBy == [h[0]])
    }

    /// Escaping needs fewer than half of the other players: 3 players allow none, 4 allow 1 catch, 8 allow 3.
    @Test(arguments: [(2, 0), (3, 0), (4, 1), (5, 1), (6, 2), (7, 2), (8, 3)])
    func escapeThreshold(players: Int, mostCatches: Int) throws {
        for catches in 0..<players {
            var game = try Harness(players: players)
            game.run(to: .vote)
            for id in game.honest.prefix(catches) { try game.vote(id, saboteur: game.saboteur) }
            game.timeOut()
            let result = try game.view("P0").result!
            #expect(result.saboteurEscaped == (catches <= mostCatches), "\(catches) of \(players - 1)")
            #expect(result.points[game.saboteur]?.escaping == (catches <= mostCatches ? 200 : 0))
        }
    }

    @Test func theSaboteursSuspectVoteScoresNothing() throws {
        var game = try Harness()
        game.run(to: .vote)
        try game.vote(game.saboteur, saboteur: game.honest[0])
        game.timeOut()
        let result = try game.view("P0").result!
        #expect(result.points[game.saboteur] == PointsEarned(escaping: 200))
        #expect(result.spottedBy.isEmpty)
    }

    @Test func finalRoundScoresDouble() throws {
        var game = try Harness()
        while game.engine.round.number < 6 { game.timeOut() }
        #expect(try game.view("P0").pointsMultiplier == 2)
        game.run(to: .vote)
        let h = game.honest
        try game.vote(h[1], funniest: h[0], saboteur: game.saboteur)
        game.timeOut()
        let points = try game.view("P0").result!.points
        #expect(points[h[0]]?.funny == 200)
        #expect(points[h[1]]?.spotting == 200)
        #expect(points[game.saboteur]?.escaping == 400)
    }

    @Test func bestAnswerIsTheOneWithTheMostFunnyVotes() throws {
        var game = try Harness()
        game.run(to: .vote)
        let h = game.honest
        try game.vote(h[1], funniest: h[0])
        game.timeOut()
        game.timeOut()
        game.run(to: .vote)
        let winner = game.ids[0], prompt = game.engine.round.prompt
        for id in game.ids.dropFirst() { try game.vote(id, funniest: winner) }
        #expect(try game.view("P0").bestAnswer == nil)
        game.run(to: .finished)
        let best = try game.view("P0").bestAnswer
        #expect(best?.author == winner)
        #expect(best?.votes == 3)
        #expect(best?.prompt == prompt)
    }

    @Test func nobodyCanPickTheirOwnAnswer() throws {
        var game = try Harness()
        game.run(to: .vote)
        for id in game.ids {
            #expect(throws: RuleViolation.cannotPickOwnAnswer) { try game.vote(id, funniest: id) }
            #expect(throws: RuleViolation.cannotPickOwnAnswer) { try game.vote(id, saboteur: id) }
        }
        #expect(throws: RuleViolation.noSuchAnswer) { try game.engine.handle(.voteFunniest(99), from: "P0") }
    }

    @Test func skippedVotesScoreNothing() throws {
        var game = try Harness()
        game.run(to: .unmask)
        let result = try game.view("P0").result!
        for id in game.honest { #expect(result.points[id] == PointsEarned()) }
        #expect(result.points[game.saboteur] == PointsEarned(escaping: 200))
    }

    @Test func voteEndsWhenBothPicksAreInFromEveryone() throws {
        var game = try Harness()
        game.run(to: .vote)
        for id in game.ids {
            #expect(game.engine.phase == .vote)
            let other = game.ids.first { $0 != id }!
            try game.vote(id, funniest: other)
            #expect(game.engine.phase == .vote)
            try game.vote(id, saboteur: other)
        }
        #expect(game.engine.phase == .unmask)
    }

    @Test func scoresAddUpAcrossRoundsAndTiesShareTheWin() throws {
        var foundTie = false
        for seed in 0..<40 {
            var game = try Harness(seed: UInt64(seed))
            var totals: [PlayerID: Int] = [:]
            while game.engine.phase != .finished {
                game.timeOut()
                if game.engine.phase == .unmask {
                    for (id, earned) in try game.view("P0").result!.points { totals[id, default: 0] += earned.total }
                }
            }
            #expect(totals == game.engine.scores)
            let best = totals.values.max()
            let expected = game.ids.filter { totals[$0] == best }
            #expect(try game.view("P0").winners == expected)
            foundTie = foundTie || expected.count > 1
        }
        #expect(foundTie)
    }
}
