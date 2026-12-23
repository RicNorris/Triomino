# Publishing plan: from desktop prototype to Android game

Written 22 December 2026 against commit `649cb31` (local and GitHub `main` are identical).

Goal: an Android game on Google Play where people play each other online, with a
tutorial, a phone-first UI, and income from ads and a "remove ads" purchase.

## 1. Where the game stands

### What works

- The project imports and runs in Godot 4.7.1.
- All 12 offline test files pass, and so does the host/client test over a real
  local network connection.
- 120 simulated matches (40 each with 2, 3 and 4 players) all finished; none got stuck.
- The computer already has the Android SDK (API 36.1), NDK 28.2 and Java 21.
  Godot's Android export templates are not installed yet.

### What blocks a release

| Problem | Evidence |
| --- | --- |
| Online play needs the host's IP address and a forwarded router port. Phones on mobile data generally can't host this way. | `scripts/lobby_code.gd`, README "Play over a network" |
| If your opponent leaves a two-player match, you stay in it alone. No win, no message. | Reproduced |
| With 3-4 players, someone leaving can skip another player's turn, and the leaver's tiles vanish from the game. | Reproduced |
| No reconnecting. A phone call or a Wi-Fi drop ends your match; if the host drops, everyone's ends. | `scripts/main.gd`, `_on_server_disconnected` |
| Every player's hand is sent to every phone, so a modified app could show opponents' tiles. | `broadcast_round_started` sends all trays |
| The host's device is the referee, so the host can cheat. | Same design |
| The UI is unreadable on phones: the desktop layout just shrinks. In portrait, text is a few pixels high. | Screenshots at 412x915 and 915x412 |
| No touch panning or pinch zoom. The board pans only with the right or middle mouse button. | `scripts/board.gd`, `_gui_input` |
| Placed tiles can end up hidden behind the hand tray. | Screenshots |
| No single-player, tutorial, sound, settings or saved data. | Not in the code |

## 2. Rules check

Compared with the 2024 Goliath *Triominos Original* instruction sheet (current
publisher), and with the older 2009 Pressman sheet. The two differ, so "official"
depends on the edition. The code already follows Goliath almost exactly, and this
plan keeps Goliath as the standard.

| Rule (Goliath 2024) | In the game? |
| --- | --- |
| 56 tiles; 9 each for 2 players, 7 each for 3-4 | Yes |
| Everyone draws a tile, highest starts, ties redraw | Yes |
| Touching corners must all match | Yes |
| Score = sum of the tile | Yes |
| Bridge +40, hexagon +50, double +60, triple +70 | Yes, with one difference below |
| May draw even when able to play; up to 3 draws at -5 each | Yes |
| Three failed draws: -25 in total | Yes |
| Empty well: skip the turn, no penalty | Yes |
| Going out: +25 plus opponents' remaining tiles | Yes |
| Blocked game: **each player** subtracts their own remaining tiles | **Different.** Only the lowest hand's score changes (closer to the Pressman rule) |
| Tournament game: rounds continue until someone passes 400, then highest score wins | **Missing.** Each match is one round |
| Bridge requires the tile's other two sides to be free | **Different.** The game also gives +40 when two sides touch. Rare: 5 of 71 bridges in the simulations |

The Pressman sheet also has a starting bonus (+10 for a triple, +40 for 0-0-0) and
-10 for passing on an empty well. Those are not in the Goliath rules, so they stay out.

Work: fix the two differences and add two modes, **Quick** (one round) and
**Classic 400**. In the simulations the winner's median score for one round was about
130-180, so Classic should take around 2-4 rounds.

## 3. The name: Tresquina (chosen 23 December 2026)

"Triominos" is a registered trademark of Goliath, and they have their own Triominos
app. "Triomino" was too close: it risked a takedown after launch. The new name comes
from the Portuguese "tres esquinas", three corners. The app ID is `com.tresquina.app`
and can never change after the first Play upload.

Checked on 23 December 2026:

| Where | Result for "Tresquina" |
| --- | --- |
| Google Play search, Portugal and US | No app with this name |
| App Store search, Portugal | No app with this name |
| TMview (EU, Portuguese, US and other registers), exact and similar names | Nothing |
| USPTO search | Nothing |
| Web | A restaurant page and a marketing firm in Latin America |
| `tresquina.com`, `.app` | Not registered (`.pt` does not resolve) |

Not checked: EUIPO eSearch itself (TMview carries its data), company-name registers,
unregistered names in use, and other countries' app stores. This is not legal advice.
An hour with a trademark lawyer before launch is worth it.

Still to follow: our own rules and tutorial text, our own art style, and no
"Triominos" in the title, icon, description or keywords.

## 4. Technical plan

**Keep Godot.** The rules, tests and multiplayer messages all carry over, and Godot
exports to Android and the web.

**Use a small central server.** Run the same project without graphics on a rented
Linux server. It holds the tiles, checks every move and sends each player only what
they may see. Phones connect out to it over a secure WebSocket, so nobody touches a
router. Room codes become short, such as `K7QM`.

Why not Nakama, the main ready-made alternative: it brings accounts and matchmaking,
but the rules would need rewriting in another language and maintaining twice. It is
worth reconsidering if we later want leagues, friends lists and chat.

### Phase 1: Solid rules engine (done, 22 December 2026)

- Move the rules out of the UI into a standalone engine on an integer triangle grid.
  Today legality is worked out from pixel positions on the visible board.
- Apply the rule fixes and the 400-point mode.
- Add computer opponents at three levels.
- Done when: existing tests pass, new rule tests pass, and thousands of bot matches finish.

### Phase 2: Phone-first UI and tutorial (built, 23 December 2026; not yet tried on a real phone)

- Portrait layout: opponents on top, board in the middle, hand at the bottom, large
  touch targets.
- Drag a tile to the board or tap a highlighted spot; tiles turn by themselves; one-finger pan;
  pinch zoom; automatic framing of the board.
- Interactive tutorial, about two minutes: match a side, rotate, draw, bridge,
  hexagon, going out. Plus a rules page.
- Home screen, settings, sound, vibration. The numbers on the tiles already
  carry everything the colours do.
- Portuguese and English from the start.
- Done when: a first-time player finishes the tutorial and a bot match on a real
  phone without help.

### Phase 3: Android build (started 23 December 2026)

Done: export templates, app icon, and a signed test build (`builds/tresquina-test.apk`)
that targets API 36 and passes the 16 KB page checks. Still to do: run it on a real
phone. The app bundle builds with `tools/build_play.ps1` (README) and was checked with a
throwaway key; the owner made the real upload key on 23 December 2026.


- Install export templates, create the signing key, and build the app bundle.
- Target API 36, required for new apps since 31 August 2026.
- Check 16 KB memory-page support in the finished build. Reports for Godot are mixed,
  so test this early.
- Checked on an Android 16 emulator (23 December 2026): install, start, touch, dragging, Back, on-screen keyboard, camera notch, vibration calls, leaving and returning. Still needs a real phone for feel, sound and speed.
- Matches against the computer are saved after every move and can be continued.
- Done when: the signed app runs on a real phone and Play accepts the upload.

### Phase 4: Online play (built and hosted, 23 December 2026)

Done and tested on one computer and an Android emulator: tables by code, quick match,
turn timer, reconnecting (also after the app was closed), the computer filling in for
absent players, and animal names for strangers. The server runs on Fly.io in Frankfurt
(README, "The hosted server"). A whole match between the Android emulator and this
computer was played through it, with the phone offline for 12 seconds in the middle.
**Still to do: play between two real phones on different mobile networks.** Left for later: emotes and share links (links need a
web address).

Original plan:

- Private rooms by code or share link, and quick match.
- Quick match offers a clearly labelled computer opponent if nobody turns up. A new
  game has few players online, and an empty queue would lose them.
- Turn timer, reconnecting to a match in progress, and a bot taking over for leavers.
- Guest play with no sign-up. Preset names and emotes instead of free chat, which
  avoids moderation work.
- Done when: two phones on different mobile networks finish a match, including one
  going offline and coming back.

### Phase 5: Money, then store release

See sections 5 and 6.

### Later

Daily puzzle, turn-by-turn matches with notifications, ranked play, web version, iPhone.
iPhone needs a Mac to build and Apple's yearly developer fee.

## 5. How it makes money

Goliath's app is the benchmark: roughly 1.7 million Android installs (third-party
estimate), ads, and a $6.99 "Disable Ads" purchase on the US App Store. Reviewers complain about
ads in the middle of matches and purchases that don't restore. That is the opening:
**never interrupt a match, and make the purchase work.**

| Source | Design |
| --- | --- |
| Full-screen ads | Only between matches, never in a player's first few, at most one every few minutes |
| Optional rewarded ads | Watch to earn coins, a hint against bots, or a cosmetic trial |
| Remove ads | One-time purchase, about EUR 3.99; rewarded ads stay optional |
| Cosmetics | Tile sets and boards for coins or EUR 0.99-2.99; never affects play |
| Later | Season pass, only if people keep coming back |

Skip banners during matches: they pay the least and take board space.

### Realistic numbers

Published ad rates vary by more than 2x between sources. This is a model, not a
forecast. Per 1,000 **daily** players:

| Item | Assumption | Per day |
| --- | --- | --- |
| Full-screen ads | 2 per player, $3 per 1,000 views | $6 |
| Rewarded ads | 0.3 per player, $10 per 1,000 views | $3 |
| **Ads total** | | **about $9, or $270 a month** |

Purchases: if 1% of new installs pay EUR 3.99, every 1,000 installs bring about EUR 34
after a 15% Google cut, before tax. (Google's current fee in the EEA, UK and US is
10% on the first $1M a year plus 5% for using its billing.)

So 100 daily players is pocket money, 1,000 roughly covers costs with some left over,
and 10,000 is about $2,700 a month from ads. **Income depends on how many players
return, not on how many ads are shown.** The number to watch is how many come back the
next day and a week later. Don't pay for advertising until those are good.

### Costs

The server costs about $2.53 a month, inside Fly.io's free $5 for now. Estimates to
confirm when buying: Play developer account $25 once, a domain around EUR 10-15 a year.

## 6. Google Play checklist

1. Developer account and identity check. **Only you can do this.** A personal account
   costs $25 once and needs an official ID. Google also requires signing in to the Play
   Console app on a **real, unrooted phone with Android 10 or newer** before release. It
   takes about a minute and the phone need not be kept, but the emulator does not count.
2. **Closed test with 12 people for 14 days in a row.** Applies to personal accounts
   created after 13 November 2023. Organisation accounts are exempt. This is the
   longest wait, so recruit about 20 testers early.
3. Privacy policy page, Data Safety form and content rating.
4. Consent screen for ads in Europe, using Google's own tool.
5. Audience set to 13+. Targeting children brings much stricter ad rules.
6. Tax and payment details, for paid income. **Only you can do this.** Check which of
   your contact details Play will show publicly once the app earns money. Google's help
   says legal name, country and developer email are always shown, and the **full address**
   once you earn money on Play. It does not say whether ads alone count.
7. Store icon, screenshots, short video, and descriptions in Portuguese and English.
8. Release in stages: Portugal first, fix what breaks, then more countries.

## 7. Order and timing

Phases 1 to 4 are built. Order for the rest, agreed on 23 December 2026:

1. **A.** Upload key and app bundle. Meanwhile the owner opens the Play account.
2. **B.** Privacy policy and store page, in Portuguese and English. Drafts, pictures and
   form answers are in `store/`.
3. **C.** The 14-day test with 12 people, without ads.
4. **D.** During that test: ads with the European consent screen, then the "remove ads"
   purchase, sent to the same testers as updates.
5. **E.** Public release, in stages.

The coding is not the slow part. The calendar is set by the identity check, finding
12 testers, the 14-day test, Google's review and trying builds on real phones.

## 8. Decisions needed from you

1. **Name:** decided, Tresquina (`com.tresquina.app`).
2. **Developer account:** none known on 23 December 2026. A new personal account needs
   the 12-person test in section 6.
3. **Orientation:** the plan assumes portrait.
4. **Android phone for testing:** which model?

## Sources

- [Goliath 2024 rules](https://funskoolindia.com/wp-content/uploads/2025/04/4935900-Triominos-Original-2024-Instruction-Sheet.pdf), [Pressman 2009 rules](http://www.boardgamecapital.com/game_rules/tri-ominos.pdf)
- [Trademark owner record](https://trademarks.justia.com/owners/goliath-ip-stichting-4941266), [Goliath's app](https://apps.apple.com/us/app/-/id985321313), [install estimate](https://appgoblin.info/apps/air.nl.goliathgames.triominos)
- [Copyright and board games (ABA)](https://www.americanbar.org/groups/intellectual_property_law/publications/landslide/2014-15/march-april/not-playing-around-board-games-intellectual-property-law/)
- [Play testing rule](https://support.google.com/googleplay/android-developer/answer/14151465), [target API rule](https://developer.android.com/google/play/requirements/target-sdk), [16 KB pages](https://developer.android.com/guide/practices/page-sizes), [Play fees](https://support.google.com/googleplay/android-developer/answer/16954621)
- [Ad rates (Playwire)](https://www.playwire.com/blog/admob-ecpm-benchmarks-what-publishers-should-expect), [ad rates (Playio)](https://blog.playio.co/mobile-game-ecpm-benchmarks-2026)
- [Godot 16 KB report](https://forum.godotengine.org/t/release-aab-violates-android-15-16kb-page-alignment-requirement-4-6-2/140036), [Godot AdMob plugin](https://godot-sdk-integrations.github.io/godot-admob), [Godot billing plugin](https://github.com/godot-sdk-integrations/godot-google-play-billing)
