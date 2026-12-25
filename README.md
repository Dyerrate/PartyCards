# Party card game for iPhone

Working title in `Config/Game.xcconfig` (`GAME_NAME`), the only place it is set.

## Status
- A game is for 2 to 8 real people, each on their own iPhone. There is no solo play and there are no bots.
- **Tested:** the rules and shared games in `CardTable/`, with simulated players.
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
- `CardTable/Sources/StandIns`: simulated players and a game log, for tests and the gallery only. Real games never use them.
- `CardTable/Sources/SharedPlay`: games across phones: dealer, lobby, dropouts, takeover. See `SHAREPLAY.md`.
- `CardTable/Sources/NearbyPlay`: connections between phones in one room, over peer-to-peer Wi-Fi, encrypted. The host lets each phone in after both show the same four digits.
- `App/`: screens. Portrait and landscape artboards are laid out in design points and scaled to the phone by `Stage`.
- `App/Resources/deck.json`: the tester's deck, 100 cards and 20 prompts.

## Launch arguments for testing
In Xcode: Product > Scheme > Edit Scheme > Run > Arguments. All but `-lobby` work in debug builds only.

| Argument | Effect |
|---|---|
| `-gallery YES` | Lists every screen and state, with made-up players |
| `-screen build-2-cards` | Opens one gallery screen. `-screen list` prints their names |
| `-log YES` | Prints when each phase of a real game starts, and each round's votes and points |
| `-lobby YES` | Opens the lobby with no connection, to try it in the simulator |

`swift test --filter transcript` prints two whole simulated games, for 2 and 8 players.
`scripts/screenshots.sh <folder> "iPhone 18 Pro"` takes a picture of every gallery screen.

## Known gaps
- Timers pause while the app is in the background. In a shared game that only happens when it is the host's phone.
- Not built from the spec: blinking characters (the drawings are single images), the deal animation, points counting up, and cards folding into a packet.
- Landscape is only for building an answer. The other landscape layouts in the spec aren't built.
- There is no sound yet, so Settings has no Sound switch.
- Interface text stops growing at the xLarge text size, because positions on the table are fixed.
