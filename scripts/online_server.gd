class_name TriominoOnlineServer
extends Node

## The central server: accepts connections, finds or creates rooms, and passes
## messages between them. Run it with scenes/server.tscn.
##
## Players send small JSON messages, which are checked here and in the room.
## The server answers with Godot values, so whole numbers and cells stay as they are.

const VERSION := 1
const DEFAULT_PORT := 28746
# No 0, O, 1, I or L, which look alike.
const CODE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 5

const MAX_CONNECTIONS := 1000
const MAX_ROOMS := 500
const MESSAGE_BURST := 20.0
# Time to connect and say what the player wants.
const GREETING_SECONDS := 10.0
# Godot drops messages that arrive together with the end of a connection, so the
# other side gets this long to read the last one and hang up.
const GOODBYE_SECONDS := 3.0


class Connection:
	var socket: TriominoOnlineSocket
	var room: TriominoOnlineRoom
	var seat_id := -1
	var opened_at := 0.0
	var budget := MESSAGE_BURST
	var is_queued := false
	## Whose limits it counts towards. Empty until the connection is open.
	var caller := ""
	## Set once there is nothing more to say.
	var ends_at := INF


var rooms: Dictionary = {}
## Far more than anybody can tap. Tests play faster.
var messages_per_second := 10.0
## So one computer cannot use up the whole server. Generous, because a mobile
## network can put many players behind one address.
var connections_per_address := 100
var rooms_per_address := 50
## See TriominoOnlineSocket.address_header.
var address_header := ""
var _listener := TCPServer.new()
var _connections: Array[Connection] = []
var _queue: Array[Connection] = []
## Room code -> who opened it.
var _room_callers: Dictionary = {}


func listen(port: int = DEFAULT_PORT, address: String = "*") -> int:
	return _listener.listen(port, address)


func stop() -> void:
	_listener.stop()
	for connection in _connections:
		connection.socket.drop()
	_connections.clear()
	_queue.clear()
	rooms.clear()
	_room_callers.clear()


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	accept_waiting()
	for room: TriominoOnlineRoom in rooms.values():
		room.tick(now)
	for connection in _connections.duplicate():
		_serve(connection, now, delta)
	_match_strangers()
	for room: TriominoOnlineRoom in rooms.values():
		_deliver(room)
		if room.is_closed:
			_close_room(room)


## Overridden by server_main.gd, which picks them up sooner.
func accept_waiting() -> void:
	while _listener.is_connection_available():
		_accept(_listener.take_connection(), Time.get_ticks_msec() / 1000.0)


func _accept(stream: StreamPeerTCP, now: float) -> void:
	if _connections.size() >= MAX_CONNECTIONS:
		stream.disconnect_from_host()
		return
	var connection := Connection.new()
	connection.opened_at = now
	connection.socket = TriominoOnlineSocket.new(stream, now)
	connection.socket.address_header = address_header.to_lower()
	_connections.append(connection)


func _serve(connection: Connection, now: float, delta: float) -> void:
	var socket := connection.socket
	socket.poll(now)
	if socket.is_open and connection.caller.is_empty():
		connection.caller = caller_of(socket.address)
		if _connections_from(connection.caller) > connections_per_address:
			_refuse(connection, "The server is full. Try again later.")
	connection.budget = minf(connection.budget + delta * messages_per_second, MESSAGE_BURST)
	while not socket.messages.is_empty():
		connection.budget -= 1.0
		if connection.budget < 0.0:
			socket.messages.clear()
			socket.close(1008)
			break
		var message: Variant = _parse(socket.messages.pop_front())
		if message is Dictionary:
			_handle(connection, message)
	var is_greeted := connection.room != null or connection.is_queued
	if now > connection.ends_at or (not is_greeted and now - connection.opened_at > GREETING_SECONDS):
		_drop(connection)
	elif socket.is_closed:
		_drop(connection)


func _parse(data: PackedByteArray) -> Variant:
	# Godot reports every bad character, which would let anybody fill the log.
	Engine.print_error_messages = false
	var json := JSON.new()
	var error := json.parse(data.get_string_from_utf8())
	Engine.print_error_messages = true
	return json.data if error == OK else null


func _drop(connection: Connection) -> void:
	connection.socket.drop()
	_connections.erase(connection)
	_queue.erase(connection)
	if connection.room != null:
		connection.room.disconnect_player(connection.seat_id)
		connection.room = null


func _handle(connection: Connection, message: Dictionary) -> void:
	if connection.room != null:
		if message.get("t") == "leave":
			var room := connection.room
			connection.room = null
			room.leave(connection.seat_id)
			connection.socket.close()
		else:
			connection.room.handle(connection.seat_id, message)
		return
	if connection.is_queued or connection.ends_at < INF:
		return
	if message.get("v") != VERSION:
		_refuse(connection, "Update the game to play online.")
		return
	match message.get("t"):
		"create":
			var room := _create_room(connection.caller)
			if room != null:
				_sit_down(connection, room, message)
			else:
				_refuse(connection, "The server is full. Try again later.")
		"join":
			_join(connection, message)
		"resume":
			_resume(connection, message)
		"quick":
			if _rooms_from(connection.caller) >= rooms_per_address:
				_refuse(connection, "The server is full. Try again later.")
				return
			connection.is_queued = true
			_queue.append(connection)
			_send(connection, {"t": "queued"})


func _join(connection: Connection, message: Dictionary) -> void:
	var room := _find_room(message)
	if room == null or room.is_quick:
		_refuse(connection, "There is no table with that code.")
	elif room.engine.is_match_active():
		_refuse(connection, "They already started. Join when the match is over.")
	elif room.seats.size() >= TriominoOnlineRoom.MAX_SEATS:
		_refuse(connection, "That table is full.")
	else:
		_sit_down(connection, room, message)


func _resume(connection: Connection, message: Dictionary) -> void:
	var room := _find_room(message)
	var token: Variant = message.get("token")
	var seat_id := room.seat_of(token) if room != null and token is String else -1
	if seat_id < 0:
		_say_goodbye(connection, {"t": "gone"})
		return
	# The old connection may not have noticed yet that it is dead.
	for other in _connections:
		if other.room == room and other.seat_id == seat_id:
			other.room = null
			other.socket.close()
	connection.room = room
	connection.seat_id = seat_id
	room.return_player(seat_id)


func _find_room(message: Dictionary) -> TriominoOnlineRoom:
	var code: Variant = message.get("code")
	return rooms.get(code) if code is String else null


func _sit_down(connection: Connection, room: TriominoOnlineRoom, message: Dictionary) -> void:
	var player_name: Variant = message.get("name", "")
	connection.seat_id = room.add_player(player_name if player_name is String else "")
	connection.room = room
	connection.is_queued = false


func _create_room(caller: String) -> TriominoOnlineRoom:
	if rooms.size() >= MAX_ROOMS or _rooms_from(caller) >= rooms_per_address:
		return null
	var room := TriominoOnlineRoom.new()
	while room.code.is_empty() or rooms.has(room.code):
		room.code = ""
		for byte in Crypto.new().generate_random_bytes(CODE_LENGTH):
			room.code += CODE_ALPHABET[byte % CODE_ALPHABET.length()]
	rooms[room.code] = room
	_room_callers[room.code] = caller
	room.tick(Time.get_ticks_msec() / 1000.0)
	return room


## Seats two strangers who asked for a quick match, longest wait first.
func _match_strangers() -> void:
	while _queue.size() >= 2:
		var room := _create_room(_queue[0].caller)
		if room == null:
			if rooms.size() >= MAX_ROOMS:
				return
			# Only this player's network is full, so the others need not wait.
			var refused: Connection = _queue.pop_front()
			refused.is_queued = false
			_refuse(refused, "The server is full. Try again later.")
			continue
		room.is_quick = true
		for index in 2:
			_sit_down(_queue.pop_front(), room, {})
		room.start_match(TriominoMatchEngine.QUICK_MATCH)


func _deliver(room: TriominoOnlineRoom) -> void:
	if room.outbox.is_empty():
		return
	var by_seat: Dictionary = {}
	for connection in _connections:
		if connection.room == room:
			by_seat[connection.seat_id] = connection
	for entry in room.outbox:
		if by_seat.has(entry[0]):
			_send(by_seat[entry[0]], entry[1])
	room.outbox.clear()


func _close_room(room: TriominoOnlineRoom) -> void:
	for connection in _connections:
		if connection.room == room:
			connection.room = null
			connection.socket.close()
	rooms.erase(room.code)
	_room_callers.erase(room.code)


func _connections_from(caller: String) -> int:
	var count := 0
	for connection in _connections:
		if connection.caller == caller:
			count += 1
	return count


func _rooms_from(caller: String) -> int:
	return _room_callers.values().count(caller)


## One home gets a whole block of IPv6 addresses, so those count together.
static func caller_of(address: String) -> String:
	if address.is_empty():
		return "unknown"
	if not address.contains(":") or address.contains("."):
		return address.get_slice(":", address.get_slice_count(":") - 1)
	var halves := address.to_lower().split("::")
	var groups := Array(halves[0].split(":", false))
	if halves.size() > 1:
		var ending := halves[1].split(":", false)
		while groups.size() + ending.size() < 8:
			groups.append("0")
		groups.append_array(ending)
	if groups.is_empty():
		return "unknown"
	return ":".join(groups.slice(0, 4).map(func(group: String) -> String: return group.lstrip("0")))


func _refuse(connection: Connection, error: String) -> void:
	_say_goodbye(connection, {"t": "error", "error": error})


func _say_goodbye(connection: Connection, message: Dictionary) -> void:
	_send(connection, message)
	connection.ends_at = Time.get_ticks_msec() / 1000.0 + GOODBYE_SECONDS


func _send(connection: Connection, message: Dictionary) -> void:
	connection.socket.send(var_to_bytes(message))
