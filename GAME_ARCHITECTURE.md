# Tresquina game architecture

The `Triomino...` class and file names are from the game's earlier name.

This guide explains where each kind of game logic belongs after the refactor.
The main idea is that `main.gd` coordinates the game, while smaller files each
own one clear responsibility.

## The short version

```text
Player input / UI            Computer opponents
	   |                      bot_player.gd
	   v                           |
	main.gd  ------ asks ----> match_engine.gd   (the referee, host only)
	   |                           +--> triangle_grid.gd
	   |                           +--> round_dealer.gd
	   |                           +--> scoring.gd
	   |                           +--> piece_catalog.gd
	   v
	multiplayer_session.gd  (sends the referee's events to every player)
	   |
	   v
	game_state.gd + board.gd + triomino_piece.gd  (what each player sees)
```

`main.gd` is still the entry point, but it should mostly answer questions such
as “what should happen next?” It should not contain the detailed algorithm for
shuffling, scoring, validating a rotation, storing all player state, or sending
RPCs.

## Files and responsibilities

### `scripts/main.gd` — game coordinator and screen logic

This script connects the UI, board, state, rules, dealer, and network session.
It handles flows that cross multiple systems, for example:

1. The host clicks **Start game**.
2. `main.gd` asks the match engine to start a match.
3. `main.gd` broadcasts the events the engine returns.
4. Every copy applies that round to its game state.
5. `main.gd` refreshes the board and visible tray.

UI-only behavior also stays here: changing labels, showing the winner window,
selecting a tray tile, and enabling or disabling buttons.

When adding code, put it in `main.gd` only if it coordinates two or more of the
specialized systems or directly updates this scene's UI.

### `scripts/match_engine.gd` — the referee

`TriominoMatchEngine` owns one match: tiles, turns, draws, scores, rounds and
the winner. It has no UI, nodes or network code, so tests can play thousands of
matches with it. `play()`, `draw()`, `remove_player()` and `start_next_round()`
either refuse with an error or return the list of events that happened.

`view_for(player_id)` returns only what that player may know. Give this, never
the engine itself, to anything that plays.

### `scripts/triangle_grid.gd` — where tiles are and what fits

`TriominoGrid` stores placed tiles on an integer triangle grid, decides whether
a tile fits, and finds bridges and hexagons. The referee and every player's
board each have one. Its header explains cells and the order of the numbers.

### `scripts/bot_player.gd` — computer opponents

Easy plays any legal tile, Medium takes the most points now, and Hard also
weighs what the next player could score. All three draw only when they must.

### `scripts/game_state.gd` — what this player's screen shows

`TriominoGameState` is each player's synchronized copy of the match. It follows
the referee's events and never decides anything:

- players and their display names;
- player order and current turn index;
- scores and lobby-only win counts;
- the piece IDs assigned to each player's tray;
- which tray pieces each player has consumed;
- the synchronized number of pieces remaining in the host's well;
- whether a lobby session and round are active.

It contains small state operations such as `begin_round()`, `apply_placement()`,
`remove_player()`, and `current_player_id()`.

It does not draw UI, calculate scores, inspect board geometry, or send network
messages. Access it from `main.gd` through `state`, for example:

```gdscript
if state.has_tray_piece(peer_id, piece_id):
	state.mark_piece_used(peer_id, piece_id)
```

### `scripts/round_dealer.gd` — trays and the well

`TriominoRoundDealer` owns round setup:

- choosing 9 pieces per player for a two-player game or 7 otherwise;
- shuffling the 56 physical piece IDs once;
- dealing consecutive, non-overlapping sections to the players;
- keeping all undealt IDs in `piece_well`.

Use `engine.dealer.rng_seed` in a test when you need a repeatable deal. Leave it at
`-1` during normal play for a randomized deal.

The well exists only on the host, because the host performs the deal. A player
can request a draw, but only the host removes a piece and broadcasts its ID.

### `scripts/scoring.gd` — score calculations

`TriominoScoring` contains no scene or network code. Its main methods are:

- `tile_value(numbers)`: adds the three tile numbers;
- `placement_score(numbers, board_features)`: adds bridge or hexagon bonuses
  and returns the full score breakdown;
- `finishing_adjustment()` and `blocked_adjustments()`: end-of-round points.

This makes scoring easy to test without starting a lobby. If you change the
base scoring formula later, change `tile_value()` here.

### `scripts/piece_catalog.gd` — the 56 legal pieces

`TriominoPieceCatalog` generates the complete unique set, converts values into
typed number arrays, and checks whether submitted numbers are a valid rotation
of a particular physical tile.

This file describes which pieces can exist. It does not decide who owns them;
that belongs to the dealer and game state.

### `scripts/multiplayer_session.gd` — transport and RPCs

`TriominoMultiplayerSession` owns ENet setup and every `@rpc` function. It turns
network messages into local signals such as:

- `register_player_requested`;
- `round_started_received`;
- `play_requested`;
- `placement_received`;
- `match_ended_received`.

It transports data but does not decide whether a move is legal or mutate the
game state. The host's `main.gd` passes each request to the match engine and
broadcasts the events of an accepted action.

Keep the `MultiplayerSession` node at the same scene path on every peer. Godot
RPCs address nodes by path, so moving or renaming it requires the same scene
change for host and clients.

### `scripts/board.gd` — drawing and input for the board

The board draws placed tiles, turns pointer positions into grid cells, shows
where the selected tile fits, and handles taps, dragging and pinching. Its `grid` answers
questions about fit; the host's referee checks every move again.

### `scripts/triomino_piece.gd` — one visual tile

This script draws one triangular piece and manages its own visual state,
numbers, rotation, selection, and availability. A piece node does not decide
whether it belongs to a player; `main.gd` reads the assignment from `state` and
shows or hides the node.

### `scripts/tile_face.gd` and `assets/tile.gdshader` — tile artwork

The shader draws a whole tile: body, coloured corner wedges and numerals. Each
number has one colour, and the wedges of touching tiles join into a disc. Change
colours in `number_color()` and numeral shapes in `numeral()`.

### `scripts/game_hud.gd` — runtime HUD composition

`TriominoGameHud` is the playing screen, built in code. Players go in a row above
the board; the message, the hand (`hand_tray.gd`) and the draw button go below it.
Upright and sideways screens arrange those three differently. It also moves a tile
that is dragged from the hand. Nothing may be placed over the board, and
`test_win_ui.gd` checks that. The tutorial uses the same class.

### `scripts/menus.gd` and `scripts/style.gd` — every other screen

`TriominoMenus` holds the home, setup, friends, rules, settings, pause and results
screens as a stack, so Back always works. It only shows things and emits signals;
`main.gd` acts on them. `TriominoStyle` has the shared colours and widgets, and
`choice.gd` is the row of buttons where one is chosen.

### `scripts/tutorial.gd` — the lesson

`STEPS` describes each step: the tiles on the table, the hand, the right tile and
its spot. `test_tutorial.gd` plays them all and checks that every table is legal.

### `scripts/saved_match.gd` — the unfinished match

After every move against the computer, `main.gd` saves the referee's state to
`user://match.dat`; the home screen then offers **Continue match**. Loading checks
that every tile is in exactly one place and every placement is legal, so a damaged
file is ignored. A match left between rounds continues with the next round.

### `scripts/settings.gd`, `scripts/sounds.gd` and `assets/pt.po`

Settings are saved on the device, except in tests. Sounds are computed at startup,
so there are no audio files. Texts are written in English in the scripts and
translated in `pt.po`; `test_translations.gd` fails when one is missing.

`main.gd` drives presentation from accepted network events. Draw flights,
placement drops, score punches, automatic-pass notices, and turn pulses never
decide or delay game state; they only visualize state that has already been
accepted.

### `scripts/online_*.gd` — playing over the internet

- `online_room.gd` is one table on the server: seats, turn timer, the match, and
  what each player may know. It has no sockets, so tests give it a pretend clock.
- `online_server.gd` finds and creates rooms and carries their messages.
  `server_main.gd` and `scenes/server.tscn` start it. A thread there only picks up new
  connections, because Godot lets few wait; everything else happens ten times a second.
- `online_socket.gd` is the server's end of a WebSocket. Do not replace it with
  Godot's `WebSocketPeer`: in 4.7.1 one malformed request aborts the whole server.
- `online_client.gd` is the phone's end. It reconnects by itself and remembers the
  seat in `user://online.dat`.

Phones send small JSON messages, and nothing in them is trusted. The server never
sends another player's tiles: `game_state.gd` counts those with negative IDs. While a
player is gone or misses two turns, the computer plays their seat until they return.
Rooms live in memory, so there must be exactly one server, and restarting it ends
every match.

The hosted server (README, "The hosted server") sits behind Fly.io's proxy, which adds
HTTPS and keeps quiet connections open. All connections come from the proxy, so
`--address-header` names the header with the player's real address. The proxy overwrites
that header, so nobody can fake it. The limits per address use it; IPv6 addresses count
per block of a home.

### `scripts/lobby_code.gd` — lobby-code encoding

This utility converts an IPv4 address and UDP port into the shareable `TRI-...`
code and decodes it again. It does not connect to the server itself.

## Who is authoritative?

Online, the server is authoritative. On the same Wi-Fi, and against the computer, the
host is, as described here. The host is authoritative for game-changing actions. A client asks to place a
piece, but it does not directly update everyone's board.

```text
Client clicks board
  -> network sends play request to host
  -> the referee validates turn, tray, rotation, and board position
  -> the referee calculates score and next turn
  -> host broadcasts the accepted placement
  -> every peer updates state, board, tray, and UI
```

This is important because trusting a client to announce its own score or legal
move would let different copies of the game disagree.

## Match and lobby lifetime

Lobby match wins live in `state.player_wins`. Starting a match resets scores and
trays but preserves those lobby-only wins. Leaving the lobby calls
`state.clear()`, so the lobby totals are removed.

The rules follow the 2024 Goliath sheet. A round ends in one of three ways:

- A player empties their tray and receives 25 points plus the value remaining in
  every opponent's tray.
- The well is empty and nobody can move. Every player loses the value of their
  own remaining tiles.
- Only one player is left. They win the match. A leaver's tiles return to the well.

A quick match is one round. A classic match keeps playing rounds until one ends
with someone at 400 points or more. The highest score wins the match.

## How draw-from-well works

The draw flow follows this route:

1. `main.gd` receives `DrawFromWellButton.pressed`.
2. `multiplayer_session.gd` sends a client-to-host draw request.
3. The host's `main.gd` passes it to the match engine, which checks the turn,
   the draw limit and the well.
4. `round_dealer.gd` removes and returns one piece ID from `piece_well`.
5. The host broadcasts the accepted draw through `multiplayer_session.gd`.
6. Every peer uses `game_state.gd` to append that ID to the correct tray.
7. The requesting player's copy reveals the newly drawn tile in its tray UI.
8. After a third draw, the host checks every unused tray piece in all three
   rotations. If none fits an open board position, it broadcasts an automatic
   turn pass together with the updated scores and 25-point draw penalty. If a
   piece fits after the third draw, the normal draw cost is 15 points.

Do not let each client draw independently from its own random well. Only the
host should remove the piece, then tell every client what was drawn.

Drawing keeps the same player's turn while fewer than three pieces have been
drawn, or when a legal move exists after the third draw. The host also
broadcasts the remaining well count, allowing every peer to disable its draw
button when that count reaches zero. With an empty well, unplayable turns pass
without a penalty; if every tray is unplayable, the host settles the blocked
match immediately.

## A practical rule for future code

Ask what the new code is responsible for:

- A rule about turns, rounds or winning? Put it in `match_engine.gd`.
- What fits where, or shape detection? Put it in `triangle_grid.gd`.
- How the computer plays? Put it in `bot_player.gd`.
- Something each screen must remember? Put it in `game_state.gd`.
- Dealing or well contents? Put it in `round_dealer.gd`.
- Point calculation? Put it in `scoring.gd`.
- Legal piece definitions or rotations? Put it in `piece_catalog.gd`.
- Network transport or an RPC? Put it in `multiplayer_session.gd`.
- Drawing the board, zoom or pointer input? Put it in `board.gd`.
- One tile's visuals? Put it in `triomino_piece.gd`.
- Connecting those systems or updating this screen? Put it in `main.gd`.

That separation keeps individual functions small and lets tests exercise rules
without having to simulate the complete game screen.

## Tests

The `tests/` folder mirrors these boundaries:

- `test_complete_piece_set.gd` checks the catalog;
- `test_player_trays.gd` checks the dealer, well, state, and local tray view;
- `test_match_engine.gd` checks every rule, the grid, and players leaving;
- `test_bot_matches.gd` plays complete matches between computer opponents;
- `test_scoring_patterns.gd` checks point calculations;
- `test_placement_rules.gd` checks what fits;
- `test_win_ui.gd` and `test_match_end_rules.gd` check what players see when
  rounds and matches end;
- `test_starting_player.gd` checks the official starting draw;
- `test_multiplayer_host.gd` and `test_multiplayer_client.gd` run together and
  check the full network flow on the same Wi-Fi;
- `test_online_room.gd` checks the server's rooms, secrets, timers and bad messages;
- `test_online_play.gd` plays two complete games against each other through a real
  server, with lost connections, and sends the server malformed requests;
- `test_online_limits.gd` checks that one address cannot use up the server.

`load_online_server.gd` is not a test: it plays hundreds of matches at once against a
running server to measure it.

Run them all at once from Git Bash (about half a minute):

```bash
GODOT=/path/to/godot tests/run_all.sh
```
