# Party card game for iPhone

Working title in `Config/Game.xcconfig` (`GAME_NAME`), the only place it is set.

## Status
- **Tested:** the rules and simulated players in `CardTable/` (46 tests, Swift 6.1 on Linux).
- **Not compiled yet:** the SwiftUI app in `App/`. It needs Xcode 16 or later. Expect a few build fixes.
- **Look:** design spec v1, used as a stand-in until the table-based redesign arrives.

## Run it
1. Open `PartyCards.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator (iOS 17 or later) and press Run.
3. For a real iPhone, pick your team under Signing and change `PRODUCT_BUNDLE_IDENTIFIER` in `Config/Game.xcconfig`.

Run the rules tests with `cd CardTable && swift test`.

## Layout
- `CardTable/Sources/GameRules`: rules, with no interface code. `RuleSet.swift` holds every timing, score and switch.
- `CardTable/Sources/LocalPlay`: simulated players for one phone. They vote at random.
- `App/`: screens. Colours, sizes and fonts are in `Theme.swift`.
- `App/Resources/deck.json`: the tester's 50-card deck, up to 7 players. `placeholder-deck.json` seats 8.

## Launch arguments for testing
In Xcode: Product > Scheme > Edit Scheme > Run > Arguments.

| Argument | Effect |
|---|---|
| `-seed 42` | Deals and simulated players use a fixed random seed |
| `-saboteur you` | That player is always the saboteur. Others: `marge`, `desmond`, `pru`, `lyle`, `odette`, `vern`, `bernice` |
| `-speed 0.25` | Runs all timers at a quarter speed. `4` is four times faster |
| `-deck placeholder-deck` | Loads another deck file |

The number of players is set on the home screen.

## Known gaps
- Timers pause while the app is in the background (test case TC38 proposes the opposite, undecided).
- When the build timer runs out, unplayed cards on the table return to the hand and one random card is played. `timeoutPlaysCardsOnTable` switches this.
- Not built from the spec: deal animation, play-face-down flip, points counting up.
- An iPhone SE screen is tight on the build screen and needs checking.
