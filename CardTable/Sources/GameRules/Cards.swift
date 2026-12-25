import Foundation

public enum CardType: String, Codable, CaseIterable, Sendable {
    case person, thing, action, twist
}

public struct Card: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let type: CardType
    public let text: String
    /// Which of its type's drawings goes on the card, if the deck says.
    public let art: Int?

    public init(id: String, type: CardType, text: String, art: Int? = nil) {
        self.id = id
        self.type = type
        self.text = text
        self.art = art
    }
}

public struct Prompt: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// All the content for a game, loaded from a JSON data file.
public struct Deck: Codable, Equatable, Sendable {
    public var prompts: [Prompt]
    public var cards: [Card]

    public init(prompts: [Prompt], cards: [Card]) {
        self.prompts = prompts
        self.cards = cards
    }

    public static func load(from url: URL) throws -> Deck {
        try JSONDecoder().decode(Deck.self, from: Data(contentsOf: url))
    }

    /// The most players this deck can deal to, before the rules' own limit.
    public func seatsSupported(by rules: RuleSet) -> Int {
        rules.hand.map { type, count in
            count == 0 ? Int.max : cards.count { $0.type == type } / count
        }.min() ?? 0
    }

    /// Content mistakes, in plain words. Empty when the deck is fine.
    public func problems(maxWords: Int = 5) -> [String] {
        var found: [String] = []
        for (id, group) in Dictionary(grouping: cards, by: \.id) where group.count > 1 {
            found.append("Card id \(id) is used \(group.count) times")
        }
        for (id, group) in Dictionary(grouping: prompts, by: \.id) where group.count > 1 {
            found.append("Prompt id \(id) is used \(group.count) times")
        }
        for (text, group) in Dictionary(grouping: cards, by: { $0.text.lowercased() }) where group.count > 1 {
            found.append("Card text “\(text)” appears \(group.count) times")
        }
        for card in cards {
            let words = card.text.split(whereSeparator: \.isWhitespace).count
            if words == 0 { found.append("Card \(card.id) is blank") }
            if words > maxWords { found.append("Card \(card.id) has \(words) words, the limit is \(maxWords)") }
        }
        for prompt in prompts where prompt.text.allSatisfy(\.isWhitespace) {
            found.append("Prompt \(prompt.id) is blank")
        }
        return found.sorted()
    }
}
