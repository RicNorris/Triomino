class_name TriominoOnlineRoom
extends RefCounted

## One online table on the server: who sits where, and their match. Knows nothing
## about sockets. Whoever owns the room sets the time with tick(), passes on what
## players ask for, and delivers what collects in `outbox`.
##
## A seat outlives its connection. While its player is gone the computer plays for
## them, and they get the seat back when they return with their token.

const MAX_SEATS := 4
const TURN_SECONDS := 45.0
# Drawing a tile leaves at least this much time to use it.
const ACTION_SECONDS := 20.0
const OFFLINE_SECONDS := 20.0
const COMPUTER_SECONDS := 1.5
const NEXT_ROUND_SECONDS := 15.0
## After this many missed turns in a row the computer stops waiting for a player.
const MISSED_TURNS := 2
# Long enough to switch to another app and send friends the code.
const SEAT_HELD_SECONDS := 300.0
const EMPTY_SECONDS := 600.0
const HOST_AWAY_SECONDS := 30.0
const MAX_NAME_LENGTH := 20
## Strangers see these instead of the name a player typed.
const QUICK_NAMES: Array[String] = [
	"Fox", "Otter", "Owl", "Bear", "Hedgehog", "Panda", "Koala", "Rabbit",
	"Badger", "Penguin", "Dolphin", "Turtle", "Squirrel", "Lynx", "Seal", "Robin",
]

var code := ""
var is_quick := false
var host_id := -1
var engine := TriominoMatchEngine.new()
## Seat number -> {"name", "token", "connected", "computer", "away", "missed",
## "gone_since", "missed_result", "wins"}
var seats: Dictionary = {}
## [seat number, message] pairs waiting to be sent.
var outbox: Array[Array] = []
var is_closed := false

var _now := 0.0
var _deadline := INF
## The seat whose turn the computer is finishing because time ran out.
var _playing_for := -1
var _empty_since := -1.0
var _last_result: Dictionary = {}
var _match_names: Dictionary = {}
var _rng := RandomNumberGenerator.new()


# --- Seats --------------------------------------------------------------------


## Returns the new seat number, or -1 when there is no room.
func add_player(requested_name: String) -> int:
	if seats.size() >= MAX_SEATS or engine.is_match_active():
		return -1
	var seat_id := 1
	while seats.has(seat_id):
		seat_id += 1
	seats[seat_id] = {
		"name": _free_quick_name() if is_quick else _unique_name(clean_name(requested_name)),
		"token": Crypto.new().generate_random_bytes(16).hex_encode(),
		"connected": true, "computer": false, "away": false, "missed": 0,
		"gone_since": 0.0, "missed_result": false, "wins": 0,
	}
	if host_id < 0:
		host_id = seat_id
	_send(seat_id, {"t": "joined", "code": code, "token": seats[seat_id].token, "you": seat_id})
	_send_room()
	return seat_id


func seat_of(token: String) -> int:
	for seat_id in seats:
		if not token.is_empty() and seats[seat_id].token == token:
			return seat_id
	return -1


func return_player(seat_id: int) -> void:
	var seat: Dictionary = seats[seat_id]
	seat.connected = true
	_wake(seat_id)
	_send(seat_id, {"t": "joined", "code": code, "token": seat.token, "you": seat_id})
	if engine.is_match_active() or seat.missed_result:
		_send(seat_id, snapshot_for(seat_id))
	seat.missed_result = false
	_send_room()


func disconnect_player(seat_id: int) -> void:
	var seat: Dictionary = seats[seat_id]
	seat.connected = false
	seat.gone_since = _now
	if engine.current_player() == seat_id:
		_deadline = minf(_deadline, _now + OFFLINE_SECONDS)
		_send_clock()
	_send_room()


## Leaving for good. In a match the computer keeps the seat.
func leave(seat_id: int) -> void:
	if engine.is_match_active():
		var seat: Dictionary = seats[seat_id]
		seat.computer = true
		seat.connected = false
		seat.token = ""
		if engine.current_player() == seat_id:
			_deadline = _now + COMPUTER_SECONDS
			_send_clock()
	else:
		seats.erase(seat_id)
	if seat_id == host_id:
		_choose_host()
	if not seats.values().any(func(other: Dictionary) -> bool: return not other.computer):
		is_closed = true
	_send_room()


func _choose_host() -> void:
	host_id = -1
	for wants_connected in [true, false]:
		for seat_id in seats:
			var seat: Dictionary = seats[seat_id]
			if host_id < 0 and not seat.computer and seat.connected == wants_connected:
				host_id = seat_id


func _wake(seat_id: int) -> void:
	var seat: Dictionary = seats[seat_id]
	seat.missed = 0
	seat.away = false
	if engine.current_player() == seat_id:
		_playing_for = -1
		_deadline = maxf(_deadline, _now + ACTION_SECONDS)
		_send_clock()


static func clean_name(raw_name: String) -> String:
	var cleaned := ""
	for character in raw_name:
		var unicode := character.unicode_at(0)
		# Control characters, and invisible ones that can reorder or hide text.
		var is_hidden := (
			unicode < 32 or (unicode >= 127 and unicode < 160) or (unicode >= 0x200b and unicode <= 0x200f)
			or (unicode >= 0x2028 and unicode <= 0x202e) or (unicode >= 0x2060 and unicode <= 0x206f)
			or unicode == 0xfeff
		)
		if not is_hidden:
			cleaned += character
	cleaned = cleaned.strip_edges().left(MAX_NAME_LENGTH).strip_edges()
	return cleaned if not cleaned.is_empty() else "Player"


func _unique_name(wanted: String) -> String:
	var used := seats.values().map(func(seat: Dictionary) -> String: return seat.name.to_lower())
	var result := wanted
	var number := 2
	while used.has(result.to_lower()):
		result = "%s %d" % [wanted.left(MAX_NAME_LENGTH - 2), number]
		number += 1
	return result


func _free_quick_name() -> String:
	var used := seats.values().map(func(seat: Dictionary) -> String: return seat.name)
	var free := QUICK_NAMES.filter(func(animal: String) -> bool: return not used.has(animal))
	return free[_rng.randi_range(0, free.size() - 1)]


# --- What players ask for -----------------------------------------------------


## The message comes from the internet: nothing in it can be trusted.
func handle(seat_id: int, message: Dictionary) -> void:
	match message.get("t"):
		"play":
			var numbers := _integers(message.get("numbers"), 3)
			var cell := _integers(message.get("cell"), 3)
			var piece := _integers([message.get("piece")], 1)
			if numbers.is_empty() or cell.is_empty() or piece.is_empty():
				return
			_answer(seat_id, engine.play(seat_id, piece[0], numbers, Vector3i(cell[0], cell[1], cell[2])))
		"draw":
			_answer(seat_id, engine.draw(seat_id))
		"back":
			_wake(seat_id)
			_send_room()
		"start":
			if seat_id == host_id and not is_quick:
				start_match(
					TriominoMatchEngine.CLASSIC_TARGET if message.get("long") == true
					else TriominoMatchEngine.QUICK_MATCH
				)
		"next":
			if seat_id == host_id and engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
				_publish(engine.start_next_round())


func start_match(target_score: int) -> void:
	if engine.is_match_active():
		return
	for seat_id in seats.keys():
		if not seats[seat_id].connected:
			seats.erase(seat_id)
	if seats.size() < 2:
		_send_room()
		return
	var ids: Array[int] = []
	_match_names.clear()
	for seat_id in seats:
		ids.append(seat_id)
		_match_names[seat_id] = seats[seat_id].name
		seats[seat_id].away = false
		seats[seat_id].missed = 0
		seats[seat_id].missed_result = false
	_send_room()
	_publish(engine.start_match(ids, target_score))


func _answer(seat_id: int, result: Dictionary) -> void:
	if not result.ok:
		_send(seat_id, {"t": "rejected", "error": result.error})
		return
	var seat: Dictionary = seats[seat_id]
	seat.missed = 0
	if seat.away:
		seat.away = false
		_send_room()
	_playing_for = -1
	_publish(result)


static func _integers(value: Variant, count: int) -> Array[int]:
	var result: Array[int] = []
	if not value is Array or value.size() != count:
		return result
	for number in value:
		# JSON has no whole numbers, so 3 arrives as 3.0.
		if not (number is float or number is int) or absf(number) > 1000.0 or number != floorf(number):
			return [] as Array[int]
		result.append(int(number))
	return result


# --- Time ---------------------------------------------------------------------


func tick(time: float) -> void:
	_now = time
	if not seats.values().any(func(seat: Dictionary) -> bool: return seat.connected):
		# Nobody is watching, so the match waits.
		if _empty_since < 0.0:
			_empty_since = _now
		elif _now - _empty_since > EMPTY_SECONDS:
			is_closed = true
		return
	if _empty_since >= 0.0:
		_deadline += _now - _empty_since
		_empty_since = -1.0
	if not engine.is_match_active():
		_tidy_waiting_seats()
	elif _now >= _deadline:
		if engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
			_publish(engine.start_next_round())
		else:
			_play_for_absent_player()


func _tidy_waiting_seats() -> void:
	var is_changed := false
	for seat_id in seats.keys():
		if not seats[seat_id].connected and _now - seats[seat_id].gone_since > SEAT_HELD_SECONDS:
			seats.erase(seat_id)
			is_changed = true
	var host: Dictionary = seats.get(host_id, {})
	if host.is_empty() or (not host.connected and _now - host.gone_since > HOST_AWAY_SECONDS):
		_choose_host()
		is_changed = true
	if is_changed:
		_send_room()


func _play_for_absent_player() -> void:
	var seat_id := engine.current_player()
	var seat: Dictionary = seats[seat_id]
	if not seat.computer and not seat.away and _playing_for != seat_id:
		seat.missed += 1
		if seat.missed >= MISSED_TURNS or not seat.connected:
			seat.away = true
			_send_room()
	_playing_for = seat_id
	var action := TriominoBotPlayer.choose_action(
		engine.view_for(seat_id), TriominoBotPlayer.Level.MEDIUM, _rng
	)
	if action.type == "play":
		_publish(engine.play(seat_id, action.piece_id, action.numbers, action.cell))
	else:
		_publish(engine.draw(seat_id))


func _publish(result: Dictionary) -> void:
	var is_new_turn := false
	for event: Dictionary in result.events:
		is_new_turn = is_new_turn or event.type != "drawn"
		if event.type == "round_ended":
			_finish_round(event)
	if is_new_turn:
		_playing_for = -1
	_set_deadline(is_new_turn)
	for seat_id in seats:
		if seats[seat_id].connected:
			var events: Array = result.events.map(_event_for.bind(seat_id))
			_send(seat_id, {"t": "events", "events": events, "seconds": _seconds_left()})
	if engine.phase == TriominoMatchEngine.Phase.MATCH_OVER:
		for seat_id in seats.keys():
			seats[seat_id].away = false
			if seats[seat_id].computer:
				seats.erase(seat_id)
		_send_room()


func _finish_round(event: Dictionary) -> void:
	for winner_id in event.match_winner_ids:
		seats[winner_id].wins += 1
	var wins: Dictionary = {}
	for seat_id in seats:
		wins[seat_id] = seats[seat_id].wins
		seats[seat_id].missed_result = not seats[seat_id].connected
	event["wins"] = wins
	_last_result = event


func _set_deadline(is_new_turn: bool) -> void:
	match engine.phase:
		TriominoMatchEngine.Phase.PLAYING:
			var seat_id := engine.current_player()
			var seat: Dictionary = seats[seat_id]
			if seat.computer or seat.away or _playing_for == seat_id:
				_deadline = _now + COMPUTER_SECONDS
			elif not seat.connected:
				_deadline = _now + OFFLINE_SECONDS
			elif is_new_turn:
				_deadline = _now + TURN_SECONDS
			else:
				_deadline = maxf(_deadline, _now + ACTION_SECONDS)
		TriominoMatchEngine.Phase.ROUND_OVER:
			_deadline = _now + NEXT_ROUND_SECONDS
		_:
			_deadline = INF


func _seconds_left() -> float:
	return -1.0 if _deadline == INF else maxf(0.0, _deadline - _now)


# --- What each player may know ------------------------------------------------


func _event_for(event: Dictionary, seat_id: int) -> Dictionary:
	var result := event.duplicate()
	match event.type:
		"round_started":
			result.erase("hands")
			result["hand"] = event.hands[seat_id]
			result["hand_counts"] = _counts(event.hands)
		"drawn":
			if event.player_id != seat_id:
				result.piece_id = -1
	return result


func snapshot_for(seat_id: int) -> Dictionary:
	var placed: Array = []
	for cell in engine.grid.tiles:
		placed.append([cell, engine.grid.tiles[cell]])
	return {
		"t": "snapshot",
		"quick": is_quick,
		"names": _match_names,
		"order": engine.order,
		"scores": engine.scores,
		"hand": engine.hands.get(seat_id, []),
		"hand_counts": _counts(engine.hands),
		"placed": placed,
		"well_count": engine.well_count(),
		"turn_index": engine.turn_index,
		"draws": engine.draws_this_turn,
		"seconds": _seconds_left(),
		"result": {} if engine.phase == TriominoMatchEngine.Phase.PLAYING else _last_result,
	}


func _counts(hands: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for seat_id in hands:
		result[seat_id] = hands[seat_id].size()
	return result


func _send_room() -> void:
	var shown: Array = []
	for seat_id in seats:
		var seat: Dictionary = seats[seat_id]
		shown.append({
			"id": seat_id, "name": seat.name, "wins": seat.wins,
			"connected": seat.connected, "away": seat.away, "computer": seat.computer,
		})
	_send_all({
		"t": "room", "quick": is_quick, "host": host_id, "seats": shown,
		"in_match": engine.is_match_active(),
		"is_over": engine.phase == TriominoMatchEngine.Phase.MATCH_OVER,
	})


func _send_clock() -> void:
	_send_all({"t": "clock", "seconds": _seconds_left()})


func _send_all(message: Dictionary) -> void:
	for seat_id in seats:
		_send(seat_id, message)


func _send(seat_id: int, message: Dictionary) -> void:
	if seats[seat_id].connected:
		outbox.append([seat_id, message])
