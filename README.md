# Party card game for iPhone

Working title in `Config/Game.xcconfig` (`GAME_NAME`), the only place it is set.

## Status
- **Tested:** the rules, simulated players and shared games in `CardTable/`.
- **Only testable on two real iPhones:** the SharePlay connection itself, and nearby play without a shared network.
- **Look:** design spec v3, "The wake". Colours and fonts are in `App/Theme.swift`.

## Run it
1. Open `PartyCards.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator (iOS 17 or later) and press Run.
3. For a real iPhone, sign in to Xcode with an account on the Sub Spatial Studio LLC team. The team and app ID are in `Config/Game.xcconfig`.
4. For SharePlay, install it on two iPhones signed in to different Apple Accounts.
5. For nearby play, switch Wi-Fi on for both iPhones. They don't need a network or the internet. The app asks for Local Network access the first time.

Run the rules tests with `cd CardTable && swift test`.

## Layout
- `CardTable/Sources/GameRules`: rules, with no interface code. `RuleSet.swift` holds every timing, score and switch.
- `CardTable/Sources/LocalPlay`: simulated players for one phone. They vote at random.
- `CardTable/Sources/SharedPlay`: games across phones: dealer, lobby, dropouts, takeover. See `SHAREPLAY.md`.
- `CardTable/Sources/NearbyPlay`: connections between phones in one room, over peer-to-peer Wi-Fi, encrypted. The host lets each phone in after both show the same four digits.
- `App/`: screens. Portrait and landscape artboards are laid out in design points and scaled to the phone by `Stage`.
- `App/Resources/deck.json`: the tester's 50-card deck, up to 7 players. `placeholder-deck.json` seats 8.

## Launch arguments for testing
In Xcode: Product > Scheme > Edit Scheme > Run > Arguments.

| Argument | Effect |
|---|---|
| `-seed 42` | Deals and simulated players use a fixed random seed |
| `-saboteur you` | That player is always the saboteur. Others: `marge`, `desmond`, `pru`, `lyle`, `odette`, `vern`, `bernice` |
| `-speed 0.25` | Runs all timers at a quarter speed. `4` is four times faster |
| `-lobby YES` | Opens the lobby with no connection, to try it in the simulator |
| `-deck placeholder-deck` | Loads another deck file |
| `-bots 5` | Simulated players in a one-phone game |
| `-gallery YES` | Lists every screen and state, with made-up players. Debug builds only |
| `-screen build-2-cards` | Opens one gallery screen. `-screen list` prints their names. Debug builds only |
| `-autoplay YES` | Plays a one-phone game by itself. Debug builds only |
| `-log YES` | Prints when each phase starts, and each round's votes and points. Debug builds only |

`scripts/screenshots.sh <folder> "iPhone 18 Pro"` takes a picture of every gallery screen.

## Known gaps
- Timers pause while the app is in the background. In a shared game that only happens when it is the host's phone.
- Not built from the spec: blinking characters (the drawings are single images), the deal animation, points counting up, and cards folding into a packet.
- Landscape is only for building an answer. The other landscape layouts in the spec aren't built.
- There is no sound yet, so Settings has no Sound switch.
- Interface text stops growing at the xLarge text size, because positions on the table are fixed.
