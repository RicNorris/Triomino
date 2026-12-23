extends SceneTree

## The server's rooms, with a pretend clock and pretend connections.

const Room := preload("res://scripts/online_room.gd")

var _failures := 0
var _time := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 11
	_check_secrets_and_full_matches()
	_check_missed_turns()
	_check_disconnecting()
	_check_leaving()
	_check_waiting_room()
	_check_bad_messages()
	if _failures == 0:
		print("Online room tests passed.")
		quit()
	else:
		quit(1)


func _new_room(names: Array) -> TriominoOnlineRoom:
	var room := Room.new()
	room.code = "TESTS"
	room.engine.dealer.rng_seed = _rng.randi_range(0, 1 << 30)
	room.tick(_time)
	for player_name in names:
		room.add_player(player_name)
	return room


func _pass_time(room: TriominoOnlineRoom, seconds: float) -> void:
	var end := _time + seconds
	while _time < end:
		_time += 0.25
		room.tick(_time)


func _messages(room: TriominoOnlineRoom, seat_id: int, kind: String) -> Array:
	return room.outbox.filter(func(entry: Array) -> bool:
		return entry[0] == seat_id and entry[1].t == kind
	).map(func(entry: Array) -> Dictionary: return entry[1])


## Plays the current turn the way a phone would, through a message.
func _take_turn(room: TriominoOnlineRoom) -> void:
	var seat_id := room.engine.current_player()
	var action := TriominoBotPlayer.choose_action(room.engine.view_for(seat_id), 0, _rng)
	if action.type == "play":
		var cell: Vector3i = action.cell
		room.handle(seat_id, JSON.parse_string(JSON.stringify({
			"t": "play", "piece": action.piece_id, "numbers": action.numbers, "cell": [cell.x, cell.y, cell.z],
		})))
	else:
		room.handle(seat_id, {"t": "draw"})


func _check_secrets_and_full_matches() -> void:
	for player_count in [2, 3, 4]:
		var room := _new_room(["Ana", "Ana", "Rui", "Eva"].slice(0, player_count))
		_expect(room.seats[2].name == "Ana 2", "Names should be made different")
		room.handle(2, {"t": "start"})
		_expect(not room.engine.is_match_active(), "Only the host starts the match")
		room.handle(1, {"t": "start", "long": true})
		var rounds := 0
		while room.engine.is_match_active():
			if room.engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
				rounds += 1
				_pass_time(room, Room.NEXT_ROUND_SECONDS + 0.5)
				continue
			_check_nothing_leaks(room)
			room.outbox.clear()
			_take_turn(room)
		_expect(room.engine.scores.values().max() >= 400, "A long match should reach 400")
		_expect(_messages(room, 1, "events").back().events.back().match_over, "Players should see the result")
		_expect(room.seats.values().any(func(seat): return seat.wins == 1), "The win should be counted")
		room.outbox.clear()


## Nothing sent to a player may contain a tile from the well or another hand.
func _check_nothing_leaks(room: TriominoOnlineRoom) -> void:
	for entry in room.outbox:
		var seat_id: int = entry[0]
		var text := var_to_str(entry[1])
		for event in entry[1].get("events", []):
			_expect(not event.has("hands"), "Hands should never be sent")
			if event.type == "drawn" and event.player_id != seat_id:
				_expect(event.piece_id == -1, "Another player's draw should stay secret")
			if event.type == "round_started":
				_expect(event.hand == room.engine.hands[seat_id] or room.engine.grid.tiles.size() > 0, "Own hand only")
		for other_id in room.seats:
			_expect(other_id == seat_id or not text.contains(room.seats[other_id].token), "Tokens are private")
	for seat_id in room.seats:
		var snapshot := room.snapshot_for(seat_id)
		_expect(snapshot.hand == room.engine.hands[seat_id], "A snapshot should have the player's own hand")
		for key in snapshot:
			_expect(key in [
				"t", "quick", "names", "order", "scores", "hand", "hand_counts", "placed", "well_count",
				"turn_index", "draws", "seconds", "result",
			], "Unexpected in a snapshot: %s" % key)


func _check_missed_turns() -> void:
	var room := _new_room(["Ana", "Rui"])
	room.handle(1, {"t": "start"})
	var slow := room.engine.current_player()
	_pass_time(room, Room.TURN_SECONDS - 1.0)
	_expect(room.engine.current_player() == slow and room.engine.draws_this_turn == 0, "A turn should last its full time")
	_pass_time(room, 8.0)
	_expect(room.engine.current_player() != slow, "The computer should finish a turn that ran out")
	_expect(not room.seats[slow].away, "One missed turn is forgiven")
	while room.engine.current_player() != slow:
		_take_turn(room)
	_pass_time(room, Room.TURN_SECONDS + 1.0)
	_expect(room.seats[slow].away, "After two missed turns the computer should take over")
	while room.engine.current_player() != slow and room.engine.is_match_active():
		_take_turn(room)
	_pass_time(room, 8.0)
	_expect(room.engine.current_player() != slow, "The computer should be quick for an absent player")
	room.handle(slow, {"t": "back"})
	_expect(not room.seats[slow].away, "Coming back should return control")
	while room.engine.current_player() != slow and room.engine.is_match_active():
		_take_turn(room)
	_pass_time(room, 10.0)
	_expect(room.engine.current_player() == slow, "A returned player should get normal time again")


func _check_disconnecting() -> void:
	var room := _new_room(["Ana", "Rui"])
	room.handle(1, {"t": "start"})
	var gone := room.engine.current_player()
	var token: String = room.seats[gone].token
	room.disconnect_player(gone)
	room.outbox.clear()
	_pass_time(room, Room.OFFLINE_SECONDS - 1.0)
	_expect(room.engine.current_player() == gone, "A dropped player should get time to return")
	_pass_time(room, 10.0)
	_expect(room.engine.current_player() != gone, "The match should go on without them")
	_expect(_messages(room, gone, "events").is_empty(), "Nothing should be sent to a dead connection")
	_expect(room.seat_of(token) == gone and room.seat_of("") == -1, "The token should find the seat")
	room.return_player(gone)
	var snapshot: Dictionary = _messages(room, gone, "snapshot").back()
	_expect(snapshot.placed.size() == room.engine.grid.tiles.size(), "Returning should bring the whole board")
	_expect(not room.seats[gone].away, "Returning should give control back")

	# Everyone gone: the match waits for them.
	var tiles := room.engine.grid.tiles.size()
	room.disconnect_player(1)
	room.disconnect_player(2)
	_pass_time(room, 120.0)
	_expect(room.engine.grid.tiles.size() == tiles, "A match nobody watches should wait")
	room.return_player(1)
	_pass_time(room, 1.0)
	_expect(room.engine.is_match_active() and not room.is_closed, "It should continue when someone returns")
	room.disconnect_player(1)
	_pass_time(room, Room.EMPTY_SECONDS + 1.0)
	_expect(room.is_closed, "An empty room should close in the end")

	# The match ends while a player is away.
	room = _new_room(["Ana", "Rui"])
	room.handle(1, {"t": "start"})
	room.disconnect_player(2)
	while room.engine.is_match_active():
		if room.engine.current_player() == 1:
			_take_turn(room)
		else:
			_pass_time(room, 0.5)
	room.outbox.clear()
	room.return_player(2)
	_expect(_messages(room, 2, "snapshot").back().result.match_over, "A returning player should see how it ended")


func _check_leaving() -> void:
	var room := _new_room(["Ana", "Rui", "Eva"])
	room.handle(1, {"t": "start"})
	var token: String = room.seats[1].token
	room.leave(1)
	_expect(room.host_id == 2, "Somebody else should become host")
	_expect(room.seat_of(token) == -1, "A seat given up cannot be taken back")
	while room.engine.is_match_active():
		if room.engine.current_player() == 1:
			_pass_time(room, 0.5)
		else:
			_take_turn(room)
	_expect(room.engine.order.has(1), "The computer should have played the seat to the end")
	_expect(room.seats.keys() == [2, 3], "The seat should be free after the match")
	room.leave(2)
	room.leave(3)
	_expect(room.is_closed, "A room without people should close")


func _check_waiting_room() -> void:
	var room := _new_room(["Ana"])
	room.disconnect_player(1)
	_pass_time(room, 240.0)
	_expect(not room.is_closed and room.seats.has(1), "Sending friends the code from another app must not lose the table")
	room.add_player("Rui")
	_pass_time(room, 40.0)
	_expect(room.host_id == 2, "A host who is gone for long should be replaced")
	_pass_time(room, 60.0)
	_expect(not room.seats.has(1), "A seat should not be held forever")
	for player_name in ["", "   ", "\u202eevil", "x".repeat(500)]:
		var seat_id := room.add_player(player_name)
		_expect(seat_id < 0 or room.seats[seat_id].name.length() in range(1, Room.MAX_NAME_LENGTH + 1), "Names should be cleaned")
	_expect(not room.seats.values().any(func(seat): return seat.name.contains("\u202e")), "Hidden characters should go")
	_expect(room.add_player("Fifth") == -1 and room.seats.size() == 4, "A table has four seats")


func _check_bad_messages() -> void:
	var room := _new_room(["Ana", "Rui"])
	room.handle(1, {"t": "start"})
	var before := room.engine.save_data()
	var player := room.engine.current_player()
	var other := 3 - player
	var piece: int = room.engine.hands[player][0]
	var numbers := room.engine.numbers_of(piece)
	var junk := [null, "x", -1, 1.5, 1e300, INF, NAN, [], {}, true, [1, 2], ["a", "b", "c"], [[], [], []]]
	for wrong in junk:
		room.handle(player, {"t": wrong})
		room.handle(player, {"t": "play", "piece": wrong, "numbers": numbers, "cell": [0, 0, 0]})
		room.handle(player, {"t": "play", "piece": piece, "numbers": wrong, "cell": [0, 0, 0]})
		room.handle(player, {"t": "play", "piece": piece, "numbers": numbers, "cell": wrong})
	room.handle(player, {"t": "play", "piece": piece, "numbers": [5, 5, 5], "cell": [0, 0, 0]})
	room.handle(player, {"t": "play", "piece": piece, "numbers": numbers, "cell": [7, 7, 0]})
	room.handle(player, {"t": "play", "piece": room.engine.hands[other][0], "numbers": numbers, "cell": [0, 0, 0]})
	room.handle(other, {"t": "play", "piece": room.engine.hands[other][0], "numbers": numbers, "cell": [0, 0, 0]})
	room.handle(other, {"t": "draw"})
	room.handle(player, {"t": "next"})
	room.handle(1, {"t": "start"})
	_expect(room.engine.save_data() == before, "Nonsense and cheating should change nothing")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
