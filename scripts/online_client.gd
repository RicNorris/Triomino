class_name TriominoOnlineClient
extends Node

## This player's link to the online server. Reconnects by itself, and remembers
## the seat on the device so a match survives the app being closed.

signal queued
signal joined
signal room_changed(room: Dictionary)
signal events_received(events: Array)
signal snapshot_received(snapshot: Dictionary)
signal clock_changed
signal move_rejected(error: String)
signal connection_lost
## The connection is over. The reason is ready to be translated.
signal failed(reason: String)

const TICKET_PATH := "user://online.dat"
const CONNECT_SECONDS := 10.0
const RETRY_SECONDS: Array[float] = [0.5, 1.0, 2.0, 4.0]
const GIVE_UP_SECONDS := 180.0
const PING_SECONDS := 8.0
# Longer than this in the background, and the connection is probably dead.
const PAUSE_SECONDS := 5.0

var url := ""
var code := ""
var seat_id := -1
var room: Dictionary = {}
var is_queued := false
## Changes with every new search or table.
var search_id := 0
## Empty means the seat is not remembered between sessions.
var ticket_path := TICKET_PATH
## When the current turn runs out, in Time.get_ticks_msec(), or -1.
var deadline_msec := -1

var _token := ""
var _socket: WebSocketPeer
# A connection that is only waiting for the server to read the goodbye.
var _leaving_socket: WebSocketPeer
var _opening: Dictionary = {}
var _is_open := false
var _started_at := 0.0
var _lost_at := -1.0
var _retries := 0
var _retry_at := 0.0
var _paused_at := 0.0


func _init() -> void:
	# Tests replace the main loop. They must not read or change the player's file.
	if Engine.get_main_loop().get_script() != null:
		ticket_path = ""


func create_table(player_name: String) -> void:
	_start({"t": "create", "name": player_name})


func join_table(table_code: String, player_name: String) -> void:
	_start({"t": "join", "code": table_code, "name": player_name})


func find_match() -> void:
	_start({"t": "quick"})


## Goes back to the seat remembered on this device.
func rejoin() -> void:
	var ticket := _read_ticket()
	if ticket.is_empty():
		failed.emit("That match is over.")
		return
	code = ticket.code
	_token = ticket.token
	_start({"t": "resume", "code": code, "token": _token})


func can_rejoin() -> bool:
	return not _read_ticket().is_empty()


func is_active() -> bool:
	return not _opening.is_empty()


func is_joined() -> bool:
	return seat_id > 0


func is_host() -> bool:
	return is_joined() and room.get("host") == seat_id


func is_quick() -> bool:
	return room.get("quick", false)


func is_lost() -> bool:
	return _lost_at >= 0.0


## The computer has taken over because this player missed too many turns.
func is_away() -> bool:
	return _seat(seat_id).get("away", false)


func is_seat_connected(id: int) -> bool:
	return _seat(id).get("connected", true)


func _seat(id: int) -> Dictionary:
	for seat: Dictionary in room.get("seats", []):
		if seat.id == id:
			return seat
	return {}


func seconds_left() -> float:
	return -1.0 if deadline_msec < 0 else maxf(0.0, (deadline_msec - Time.get_ticks_msec()) / 1000.0)


func send_play(piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	_send({"t": "play", "piece": piece_id, "numbers": numbers, "cell": [cell.x, cell.y, cell.z]})


func send_draw() -> void:
	_send({"t": "draw"})


func send_start(is_long: bool) -> void:
	_send({"t": "start", "long": is_long})


func send_next_round() -> void:
	_send({"t": "next"})


## The player is here again after the computer took over.
func send_back() -> void:
	_send({"t": "back"})


## Gives the seat up, except while reconnecting: then the player can still return.
func leave() -> void:
	if not is_active():
		return
	if is_joined() and not is_lost():
		_send({"t": "leave"})
		_forget_ticket()
		# The server hangs up once it knows. Closing here could lose the message.
		_leaving_socket = _socket
		_socket = null
	_stop()


func _start(opening: Dictionary) -> void:
	_stop()
	_opening = opening
	_opening["v"] = TriominoOnlineServer.VERSION
	_connect()


func _stop() -> void:
	if _socket != null:
		_socket.close()
	_socket = null
	_opening = {}
	_is_open = false
	_lost_at = -1.0
	_retries = 0
	seat_id = -1
	is_queued = false
	search_id += 1
	room = {}
	deadline_msec = -1


func _connect() -> void:
	_is_open = false
	_started_at = _now()
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = 1 << 18
	_socket.heartbeat_interval = PING_SECONDS
	if _socket.connect_to_url(url) != OK:
		_socket = null
		_on_closed()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_paused_at = _now()
	elif what == NOTIFICATION_APPLICATION_RESUMED and is_joined() and _now() - _paused_at > PAUSE_SECONDS:
		_on_closed()


func _process(_delta: float) -> void:
	if _leaving_socket != null:
		_leaving_socket.poll()
		if _leaving_socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_leaving_socket = null
	if not is_active():
		return
	if _socket == null:
		if _now() >= _retry_at:
			_connect()
		return
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not _is_open:
		_is_open = true
		_send(_opening)
	# Answers can arrive together with the goodbye, and an answer can end it all.
	while _socket != null and _socket.get_available_packet_count() > 0:
		var message: Variant = bytes_to_var(_socket.get_packet())
		if message is Dictionary:
			_receive(message)
	if _socket == null:
		return
	if state == WebSocketPeer.STATE_CLOSED or (not _is_open and _now() - _started_at > CONNECT_SECONDS):
		_on_closed()


func _on_closed() -> void:
	_socket = null
	_is_open = false
	if not is_joined():
		_fail("Could not reach the server. Check your internet connection.")
		return
	if _lost_at < 0.0:
		_lost_at = _now()
		_retries = 0
		connection_lost.emit()
	elif _now() - _lost_at > GIVE_UP_SECONDS:
		_fail("The connection was lost.")
		return
	_retry_at = _now() + RETRY_SECONDS[mini(_retries, RETRY_SECONDS.size() - 1)]
	_retries += 1


func _fail(reason: String) -> void:
	_stop()
	failed.emit(reason)


func _receive(message: Dictionary) -> void:
	match message.get("t"):
		"queued":
			is_queued = true
			queued.emit()
		"joined":
			code = message.code
			seat_id = message.you
			is_queued = false
			_token = message.token
			_lost_at = -1.0
			_opening = {"t": "resume", "v": TriominoOnlineServer.VERSION, "code": code, "token": _token}
			_write_ticket()
			joined.emit()
		"room":
			room = message
			room_changed.emit(message)
		"events":
			_set_clock(message.seconds)
			events_received.emit(message.events)
		"snapshot":
			_set_clock(message.seconds)
			snapshot_received.emit(message)
		"clock":
			_set_clock(message.seconds)
		"rejected":
			move_rejected.emit(message.error)
		"error":
			_fail(message.error)
		"gone":
			_forget_ticket()
			_fail("That match is over.")


func _set_clock(seconds: float) -> void:
	deadline_msec = -1 if seconds < 0.0 else Time.get_ticks_msec() + int(seconds * 1000.0)
	clock_changed.emit()


func _send(message: Dictionary) -> void:
	if _socket != null and _is_open:
		_socket.send_text(JSON.stringify(message))


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _read_ticket() -> Dictionary:
	if ticket_path.is_empty() or not FileAccess.file_exists(ticket_path):
		return {}
	var file := FileAccess.open(ticket_path, FileAccess.READ)
	if file == null or file.get_length() < 8:
		return {}
	var ticket: Variant = file.get_var()
	if not ticket is Dictionary or not ticket.get("code") is String or not ticket.get("token") is String:
		return {}
	# The server forgets an empty table after a while.
	if not ticket.get("saved_at") is float or not ticket.get("url") is String or ticket.url != url:
		return {}
	var age: float = Time.get_unix_time_from_system() - ticket.saved_at
	return ticket if age < 3600.0 else {}


func _write_ticket() -> void:
	if ticket_path.is_empty():
		return
	var file := FileAccess.open(ticket_path, FileAccess.WRITE)
	if file != null:
		file.store_var({
			"code": code, "token": _token, "url": url, "saved_at": Time.get_unix_time_from_system(),
		})


func _forget_ticket() -> void:
	if not ticket_path.is_empty() and FileAccess.file_exists(ticket_path):
		DirAccess.remove_absolute(ticket_path)
