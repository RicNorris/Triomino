extends SceneTree

## One address may not use up the server, also when a hosting service stands between.

const PORT := 29747

var _failures := 0
var _server := TriominoOnlineServer.new()
var _sockets: Array[WebSocketPeer] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_callers()
	_expect(_server.listen(PORT, "127.0.0.1") == OK, "The server should start")
	_server.address_header = "Fly-Client-IP"
	_server.connections_per_address = 3
	_server.rooms_per_address = 2
	root.add_child(_server)

	for index in 2:
		_expect(await _ask("203.0.113.1", "create") == "joined", "The first tables should open")
	_expect(await _ask("203.0.113.1", "create") == "error", "One address should not open more tables")
	_expect(await _ask("203.0.113.1", "quick") == "error", "Quick matches should count as tables")
	_expect(await _ask("203.0.113.2", "create") == "joined", "Another address should not notice")

	# The refused connections go away, the two at their tables stay.
	await _until(func() -> bool: return _server._connections.size() == 3)
	_expect(await _ask("203.0.113.1", "resume") == "gone", "A third connection should be allowed")
	await _until(func() -> bool: return _server._connections.size() == 3)
	_server.rooms_per_address = 10
	_expect(await _ask("203.0.113.1", "create") == "joined", "A third connection should be allowed")
	_expect(await _ask("203.0.113.1", "create") == "error", "A fourth connection should be refused")
	_expect(await _ask("2001:db8:1:2::5", "create") == "joined", "An IPv6 address should work")

	# Two in the queue: the one whose network is full must not hold up the other.
	_server.rooms_per_address = 1
	var first := _open("203.0.113.3", "quick")
	_expect(await _answer(first) == "queued", "The first should wait")
	_server._room_callers["TEST"] = "203.0.113.3"
	var second := _open("203.0.113.4", "quick")
	_expect(await _answer(second) == "queued", "The second should wait")
	_expect(await _answer(first) == "error", "The first should be told")
	_expect(_server._queue.size() == 1, "The second should still be waiting")

	for socket in _sockets:
		socket.close(-1)
	_server.stop()
	if _failures == 0:
		print("Online limit tests passed.")
		quit()
	else:
		quit(1)


func _check_callers() -> void:
	var same := [
		["203.0.113.1", "::ffff:203.0.113.1"],
		["2001:db8:1:2::1", "2001:0DB8:0001:0002:aaaa:bbbb:cccc:dddd"],
		["2001:db8::1", "2001:db8:0:0:9::9"],
	]
	for pair in same:
		_expect(
			TriominoOnlineServer.caller_of(pair[0]) == TriominoOnlineServer.caller_of(pair[1]),
			"%s and %s should count together" % pair
		)
	_expect(
		TriominoOnlineServer.caller_of("2001:db8:1:2::1") != TriominoOnlineServer.caller_of("2001:db8:1:3::1"),
		"Different homes should count apart"
	)
	for odd in ["", ":", "::", "x", ":::::::::::"]:
		_expect(not TriominoOnlineServer.caller_of(odd).is_empty(), "Anything should give a caller")


func _open(address: String, kind: String) -> WebSocketPeer:
	var socket := WebSocketPeer.new()
	# Written differently than the server was told, as header names may be.
	socket.handshake_headers = PackedStringArray(["fly-client-ip: " + address])
	socket.connect_to_url("ws://127.0.0.1:%d" % PORT)
	socket.set_meta("say", JSON.stringify({"t": kind, "v": 1}))
	_sockets.append(socket)
	return socket


func _ask(address: String, kind: String) -> String:
	return await _answer(_open(address, kind))


## The kind of the next message, reading one at a time.
func _answer(socket: WebSocketPeer) -> String:
	var end := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < end:
		for other in _sockets:
			other.poll()
			if other.get_ready_state() == WebSocketPeer.STATE_OPEN and other.has_meta("say"):
				other.send_text(other.get_meta("say"))
				other.remove_meta("say")
		if socket.get_available_packet_count() > 0:
			return bytes_to_var(socket.get_packet()).t
		await process_frame
	return "nothing"


func _until(condition: Callable) -> void:
	var end := Time.get_ticks_msec() + 8000
	while not condition.call() and Time.get_ticks_msec() < end:
		for socket in _sockets:
			socket.poll()
		await process_frame
	_expect(condition.call(), "Refused connections should be closed")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
