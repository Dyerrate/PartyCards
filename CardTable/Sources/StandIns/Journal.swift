// Empty in release builds, so nothing here ships.
#if DEBUG
import Foundation
import GameRules

/// Writes down how a game went, for comparing with the rules.
public struct Journal {
    private var last = ""

    public init() {}

    /// The new lines, if this is a new phase.
    public mutating func note(_ table: PublicTable, at time: TimeInterval) -> [String] {
        let moment = "round \(table.round) \(table.phase.rawValue)"
        guard moment != last else { return [] }
        last = moment
        let tenths = Int((time * 10).rounded())
        var lines = ["\(tenths / 10).\(tenths % 10) s  \(moment)"]
        if table.phase == .prompt { lines.append("    prompt: \(table.prompt.text)") }
        if table.phase == .finished {
            lines.append("    won by \(table.winners.map { name($0, in: table) }.joined(separator: " and "))")
        }
        guard table.phase == .unmask, let result = table.result else { return lines }
        for answer in table.answers {
            let author = result.authors[answer.id].map { name($0, in: table) } ?? "?"
            lines.append(
                "    answer \(answer.id + 1) by \(author): \(answer.cards.map(\.text).joined(separator: " + ")); "
                    + "funniest votes \(result.funnyVotes[answer.id] ?? 0)")
        }
        lines.append(
            "    saboteur \(name(result.saboteur, in: table)), planted \(result.plantedCard.text), caught by "
                + "[\(result.spottedBy.map { name($0, in: table) }.joined(separator: ", "))], escaped \(result.saboteurEscaped)")
        for seat in table.seats {
            let points = result.points[seat.id] ?? PointsEarned()
            lines.append(
                "    \(seat.player.name): +\(points.total) (funny \(points.funny), spotting \(points.spotting), "
                    + "escaping \(points.escaping)), total \(seat.score)")
        }
        return lines
    }

    private func name(_ id: PlayerID, in table: PublicTable) -> String {
        table.seats.first { $0.id == id }?.player.name ?? id
    }
}
#endif
