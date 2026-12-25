# Party card game for iPhone

Working title in `Config/Game.xcconfig` (`GAME_NAME`), the only place it is set.

## Status
- **Tested:** the rules and simulated players in `CardTable/` (47 tests, Swift 6.1 on Linux).
- **Not compiled yet:** the SwiftUI app in `App/`. It needs Xcode 16 or later. Expect a few build fixes.
- **Look:** design spec v2, the shared wooden table. It is waiting for approval, so colours, corners and fonts are all in `App/Theme.swift`.

## Run it
1. Open `PartyCards.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator (iOS 17 or later) and press Run.
3. For a real iPhone, pick your team under Signing and change `PRODUCT_BUNDLE_IDENTIFIER` in `Config/Game.xcconfig`.

Run the rules tests with `cd CardTable && swift test`.

## Layout
- `CardTable/Sources/GameRules`: rules, with no interface code. `RuleSet.swift` holds every timing, score and switch.
- `CardTable/Sources/LocalPlay`: simulated players for one phone. They vote at random.
- `App/`: screens. Portrait and landscape artboards are laid out in design points and scaled to the phone by `Stage`.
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
- Timers pause while the app is in the background, as the host's phone will in multiplayer.
- Not built from the spec: blinking characters (the drawings are single images), the deal animation, points counting up, and cards folding into a packet.
- Name and face, lobby, and all FaceTime and reconnecting screens wait for multiplayer.
- Faces are given out in seat order.
- Interface text stops growing at the xxLarge text size, because positions on the table are fixed.
