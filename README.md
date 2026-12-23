# Tresquina

A triangular tile game for phones and computers, built with Godot 4. It is laid
out for a phone held upright and adapts to any window. English and Portuguese.

The game was called Triomino until 23 December 2026. The code, its class names and the
repository still use that word; players never see it.

## Current playable slice

- Host or join a two-to-four-player lobby with a shareable `TRI-...` code.
- Every player chooses a display name before joining.
- Play proceeds in synchronized turns on one shared board.
- The complete 56-piece set is shuffled once per round, then each player is
  dealt the next tiles in sequence: 9 each for two players, or 7 each for three
  or four players. No physical tile is repeated between players.
- Using a tile removes only that player's copy from their tray.
- On their turn, a player can draw up to three synchronized pieces from the
  host's well. After the third draw, the host automatically passes the turn
  only when none of that player's unused pieces fits the board in any rotation,
  applying the full 25-point unsuccessful-draw penalty. Playing after three
  draws costs 15 points; the extra 10 points applies only when all three fail.
- The host validates placements and keeps the board, used pieces, turns, and scores in sync.
- The deal is drawn from the complete 56-piece set using every unique combination from 0 through 5.
- Three-distinct-number tiles use the official clockwise ascending order; mirrored tiles are excluded.
- All tray pieces already show their three numbers.
- The board remains the dominant play surface while every tile in the local
  hand stays visible in one responsive, non-scrolling rack.
- Accepted draws, placements, score changes, automatic passes, and turn changes
  use the same animations and sounds on every peer.
- **Learn to play** teaches the game in six short steps on a real board.
- Tap a tile and then a glowing spot, or drag the tile to the board. It turns by
  itself to fit. Tapping a selected tile again (or **R**) turns it by hand.
- The first piece is always placed at the exact center of the board.
- Further pieces snap edge-to-edge onto open edges.
- Both numbers on a shared edge must match.
- Any additional corner that touches another corner must show the same number.
- Glowing spots show everywhere the selected tile fits.
- The view follows the layout so every tile stays visible. Drag with one finger to
  move, pinch to zoom, and press **Fit** (or **C**) to see everything again.
- Settings (name, language, sound, vibration, last match setup) are kept on the
  device in `user://settings.cfg`.
- A match against the computer is saved after every move. **Continue match** on the
  home screen picks it up again.
- Each player has a synchronized score, and the highlighted player card shows
  who is playing.
- Play against one to three computer opponents (easy, medium or hard) with no
  network.
- A quick match is one round. A classic match continues over several rounds until
  one ends with a player at 400 points or more.
- A round ends when a player empties their tray. That finisher gets 25 points
  plus the value of every opponent's remaining tiles.
- If the well is empty and nobody can play, every player loses the value of
  their own remaining tiles.
- If someone leaves, their tiles return to the well and play continues. The last
  player left wins.
- The highest settled score wins the match. A final leaderboard explains the
  ending, adjustments, tray values, and ranking on every peer.
- Lobby player rows track match wins until that player leaves the current lobby.
- Scoring includes tile values, bridges, and single/double/triple hexagon bonuses.
- The base tile-value formula remains a user-editable hook.
- Every new match starts with fresh scores, a shuffled deal, and an official
  highest-value starting draw. Active network matches cannot be reset around
  the normal ending rules.


## Run locally

Open `project.godot` in Godot 4.7 and press **F6/F5**, or run this from a terminal if Godot is on your `PATH`:

```powershell
godot --path .
```

## Build the Android test app

Needs the Godot 4.7.1 export templates, the Android SDK and Java 17 or newer.

```powershell
godot --headless --path . --export-debug "Android test" builds/tresquina-test.apk
```

## Build for Google Play

Run these in PowerShell in the project folder. The first one is needed only once.

```powershell
tools/build_play.ps1 -NewKey
```

```powershell
tools/build_play.ps1
```

The first makes the upload key, `tresquina-key\upload.jks` in your user folder. It proves
to Google that an update comes from you. **Never share it or put it in the project**, and
keep a second copy of the file and its password. If it is lost, Google can replace it on
request, because Google holds the key that signs the app players receive.

The second makes `builds/tresquina.aab`, the file to upload. Before every new upload,
raise `version/code` in the "Google Play" part of `export_presets.cfg`. The first build
puts Godot's Android project in `android/` (not in git) and downloads build tools.

## Test multiplayer on one computer

1. Run two copies of the game. In the Godot editor, use **Run Multiple Instances**
   or start the project twice from separate terminals.
2. In the first copy, open **Play with friends**, enter a name, open
   **No internet? Use the same Wi-Fi**, then **Connection
   details**, type `127.0.0.1`, then press **Create a table**.
3. Press **Copy code**.
4. In the second copy, enter a different name, paste the code, and press
   **Join with this code**.
5. In the host window, press **Start match**. Turns, placements, used tiles, and
   scores should now update in both windows.

## Play over a network

Lobby codes contain the host address and UDP port `28745`; they do not use a
central relay server.

- On the same Wi-Fi/LAN, the automatically detected local IPv4 address should
  normally work. Allow the game through the host computer's firewall if asked.
- Over the internet, use the online server instead (see **Online server**).

## Online server

Start a server on this computer:

```bash
godot --headless --path . res://scenes/server.tscn -- --port=28746 --bind=127.0.0.1
```

Test builds can use it with `ws://127.0.0.1:28746` under **Settings > Test server**.
Leave out `--bind` to let other devices on the network connect.

### The hosted server

Everybody else plays at `wss://tile-table-online.fly.dev`, set in `project.godot` as
`triomino/online/server_url`. It is one small Fly.io Machine in Frankfurt (256 MB,
always on), about $2.53 a month plus $0.02 per GB of traffic. Fly.io's Free plan covers
$5 a month. There is no spending cap: past $5, the whole month is billed.

These use `flyctl`, which is in `%USERPROFILE%\.fly\bin`. Run them in the project folder.

| To | Run |
| --- | --- |
| See whether it is running | `flyctl status` |
| Read its log | `flyctl logs` |
| Restart it (about 10 seconds) | `flyctl apps restart tile-table-online` |
| Stop it, and nearly all costs | `flyctl machine stop 185d139b3d0448` |
| Start it again | `flyctl machine start 185d139b3d0448` |
| Put changed server code online | `flyctl deploy --ha=false` |

Restarting, stopping and deploying **end every match being played**. Always deploy with
`--ha=false`: without it Fly.io makes a second Machine, and friends would land on
different ones. `Dockerfile` builds the server from only the scripts listed in
`.dockerignore`, so a new script that the server needs must be added there. `fly.toml`
holds the settings. If the messages between game and server change, raise `VERSION` in
`online_server.gd`; older apps are then told to update.

One address can hold 100 connections and 50 tables, out of 1000 and 500 in all.

Measured there on 23 December 2026 with `tests/load_online_server.gd`: 800 people
playing at once used 117 of 209 MB and about 10% of a processor. Fly.io promises this
size only 6.25% for long, enough for roughly 400, and lets it go above that for a while.
