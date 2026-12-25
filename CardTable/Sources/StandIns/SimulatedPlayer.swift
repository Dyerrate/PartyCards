// Empty in release builds, so nothing here ships.
#if DEBUG
import Foundation
import GameRules

/// A stand-in for a person, for tests and the gallery of screens. Real games never have one.
/// It sees only its own `PlayerView`, like any other player.
/// It can't tell what is funny or suspicious, so its votes are random.
public struct SimulatedPlayer {
    public let id: PlayerID
    private var plannedFor: Moment?
    private var plan: [(time: TimeInterval, action: PlayerAction)] = []

    private struct Moment: Equatable {
        let round: Int
        let phase: Phase
    }

    public init(id: PlayerID) { self.id = id }

    /// The actions that are due now.
    public mutating func act(on view: PlayerView, now: TimeInterval, random: inout RandomSource) -> [PlayerAction] {
        let moment = Moment(round: view.round, phase: view.phase)
        if plannedFor != moment {
            plannedFor = moment
            plan = makePlan(for: view, now: now, random: &random)
        }
        let due = plan.prefix { $0.time <= now }.map(\.action)
        plan.removeFirst(due.count)
        return due
    }

    private func makePlan(
        for view: PlayerView, now: TimeInterval, random: inout RandomSource
    ) -> [(time: TimeInterval, action: PlayerAction)] {
        switch view.phase {
        case .role:
            return [(now + .random(in: 1...4, using: &random), .ready)]
        case .build:
            let lockTime = now + .random(in: 6...22, using: &random)
            let cards = chooseCards(from: view, random: &random)
            return cards.map { (lockTime, .place(cardID: $0.id)) } + [(lockTime, .lockIn)]
        case .vote:
            let others = view.answers.map(\.id).filter { $0 != view.myAnswer }
            guard let funniest = others.randomElement(using: &random),
                  let suspect = others.randomElement(using: &random) else { return [] }
            let first = now + .random(in: 2...7, using: &random)
            return [(first, .voteFunniest(funniest)),
                    (first + .random(in: 1...6, using: &random), .voteSaboteur(suspect))]
        case .prompt, .reveal, .unmask, .finished:
            return []
        }
    }

    /// Orders of card types that read as a sentence.
    static let shapes: [[CardType]] = [
        [.person], [.thing],
        [.action, .person], [.action, .thing], [.person, .twist], [.thing, .twist], [.action, .twist],
        [.person, .action, .thing], [.person, .action, .person], [.action, .thing, .twist], [.action, .person, .twist],
    ]

    private func chooseCards(from view: PlayerView, random: inout RandomSource) -> [Card] {
        let planted = view.requiredCard
        let shapes = Self.shapes.filter { planted == nil || $0.contains(planted!.type) }
        var hand = view.hand.shuffled(using: &random)
        if let planted {
            // At the end, so it is the first of its type to be picked.
            hand.removeAll { $0 == planted }
            hand.append(planted)
        }
        return shapes.randomElement(using: &random)!.compactMap { type in
            hand.lastIndex { $0.type == type }.map { hand.remove(at: $0) }
        }
    }
}
#endif
