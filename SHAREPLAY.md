# Playing over SharePlay: plan

Nothing here is built yet. Networking waits for the paper playtest.

## How it fits
Every phone runs the app. One phone is the host and runs `GameEngine`. Everyone, the host included, plays through two messages:

- **To the host:** `PlayerAction` ("place this card", "vote for answer 3").
- **From the host, to one player at a time:** that player's `PlayerView`, plus the time left.

Both types already exist, are Codable, and are tested not to carry another player's cards or the saboteur's identity. The screens draw only from `PlayerView`, so they don't change.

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
- Screen sharing or mirroring shows the hand. Plan: cover the cards while the screen is being captured.
- If the host's app goes to the background it may stop. This has to be tested on real phones.
- Needs the Group Activities entitlement, and two or more real iPhones to test.

## One connection instead of two
From iOS 17, iPhones brought together can start SharePlay without a FaceTime call. That could cover same-room and remote play with one connection, in place of the separate local one in the onboarding doc. Recommended, not yet decided.

Sources: [GroupSessionMessenger](https://developer.apple.com/documentation/groupactivities/groupsessionmessenger), [send(_:to:)](https://developer.apple.com/documentation/groupactivities/groupsessionmessenger/send(_:to:)-2a4ku), [participant limit](https://developer.apple.com/forums/thread/695814), [SharePlay by AirDrop](https://developer.apple.com/videos/play/wwdc2023/10239/), [SharePlay security](https://support.apple.com/guide/security/sec3a159a893/web)
