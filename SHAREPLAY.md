# Playing over SharePlay: plan

The game logic is in `CardTable/Sources/SharedPlay` and is tested over a pretend connection. `App/SharePlayLink.swift` joins it to SharePlay, which only two real iPhones can test.

## How it fits
Every phone runs the app. One phone is the host and runs `GameEngine`. Everyone, the host included, plays through two messages:

- **To the host:** `PlayerAction` ("place this card", "vote for answer 3").
- **From the host, to one player at a time:** a `Snapshot` with that player's `PlayerView`, the time left and who is at the table.

Both are tested not to carry another player's cards or the saboteur's identity. The screens draw only from what a snapshot holds.

`GroupSessionMessenger.send(_:to: .only(participant))` delivers a message to one participant. The view is a full snapshot, so a late or returning player just gets the current one.

## What each phone knows
| | Everyone | Only that player | Host phone, never shown |
|---|---|---|---|
| Role to build | Prompt, scores, who is finished | Own hand, own role, own marked card, own table cards | All hands, saboteur |
| Reveal and vote | Answers flipped so far, without names | Which answer is theirs, own votes | Authors, all votes |
| Unmask | Saboteur, planted card, authors, points | New hand | Other hands |

How many cards a player has put down is never shown, because it would match them to an answer.

## Limits to design around
- The host phone holds every secret in memory. This suits friends, not competitive play.
- SharePlay allows up to 33 people and can't be capped. Extra people need a watch-only view.
- If the host's phone drops, every phone freezes its timers for up to 15 seconds. After that another phone takes over, keeps the public scores and redeals, so no secrets are handed over. Each phone has to notice a silent host itself, for example with a regular heartbeat.
- Screen sharing or mirroring shows the hand. The app covers the cards while the screen is being captured.
- If the host's app goes to the background it may stop. This has to be tested on real phones.
- Needs the Group Activities entitlement, and two or more real iPhones to test.

## How a dealer is chosen
- A phone that finds nobody dealing for 2 seconds becomes the dealer. Phones that join later follow it.
- Every phone says hello once a second, and the dealer sends each phone its own snapshot. After 3 quiet seconds a phone counts as dropped, or, if it was the dealer, every timer stops.
- After 15 quiet seconds the next phone in line takes over with a higher term. It knows only what was public: scores, round, prompts used and the best answer. It deals the round again.
- Two phones that both think they are dealing settle it the same way everywhere: higher term, then a game over a lobby, then the lower ID. An old dealer that wakes up listens for 2 seconds first.
- Each phone makes one lasting player ID, so someone who drops out gets their seat and hand back.

## Same room
From iOS 17, SharePlay can start without a FaceTime call, so the same connection covers both. "On FaceTime" opens Apple's own sheet when there is no call, which starts one with the game attached. "In this room" uses a different connection (`CardTable/Sources/NearbyPlay`): direct Wi-Fi between the phones, with the same messages and rules on top.

Sources: [GroupSessionMessenger](https://developer.apple.com/documentation/groupactivities/groupsessionmessenger), [send(_:to:)](https://developer.apple.com/documentation/groupactivities/groupsessionmessenger/send(_:to:)-2a4ku), [participant limit](https://developer.apple.com/forums/thread/695814), [SharePlay by AirDrop](https://developer.apple.com/videos/play/wwdc2023/10239/), [SharePlay security](https://support.apple.com/guide/security/sec3a159a893/web)
