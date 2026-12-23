extends SceneTree

## Plays many quick matches at once against a running server, and says how fast it
## answered. Not a test: tests/run_all.sh leaves it out.
##   godot --headless --path . --script res://tests/load_online_server.gd -- \
##     --url=ws://127.0.0.1:28746 --players=200 --seconds=50 --think=2
## Start the server with --connections-per-address=1000 for this. --think=0 plays as
## fast as the server allows; a very large one leaves everybody sitting still.


class Player:
	var socket: WebSocketPeer
	var is_open := false
	var id := -1
	var hand: Array = []
	var order: Array = []
	var turn := 0
	var grid := TriominoGrid.new()
	var plays_at := INF
	var sent_at := -1
	var starts_at := 0.0


var _url := "ws://127.0.0.1:28746"
var _seconds := 50.0
var _think := 2.0
var _players: Array[Player] = []
var _definitions: Array[Array] = TriominoPieceCatalog.generate_complete_set()
var _rng := RandomNumberGenerator.new()
var _started := Time.get_ticks_msec()
var _waits: Array[int] = []
var _matches := 0
var _lost := 0
var _refused := 0
var _reported := 0.0


func _init() -> void:
	Engine.max_fps = 60
	var count := 200
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--url": _url = value
			"--players": count = int(value)
			"--seconds": _seconds = float(value)
			"--think": _think = float(value)
	for index in count:
		var player := Player.new()
		# Arrive over a few seconds, as people would, not in one instant.
		player.starts_at = index * 5.0 / count
		_players.append(player)


func _process(_delta: float) -> bool:
	var now := (Time.get_ticks_msec() - _started) / 1000.0
	for player in _players:
		_run_player(player, now)
	if now - _reported >= 10.0:
		_reported = now
		_report(now)
	if now < _seconds:
		return false
	_report(now)
	return true


func _report(now: float) -> void:
	var open := _players.filter(func(player: Player) -> bool: return player.is_open).size()
	_waits.sort()
	var middle := _waits[_waits.size() / 2] if not _waits.is_empty() else -1
	var slow := _waits[int(_waits.size() * 0.99)] if not _waits.is_empty() else -1
	print("%3.0f s: %d connected, %d moves answered, %d matches finished, answer time %d ms usual, %d ms slowest 1%%, %d lost, %d refused" % [
		now, open, _waits.size(), _matches, middle, slow, _lost, _refused])


func _run_player(player: Player, now: float) -> void:
	if player.socket == null:
		if now >= player.starts_at:
			player.socket = WebSocketPeer.new()
			player.socket.inbound_buffer_size = 1 << 18
			player.socket.connect_to_url(_url)
		return
	player.socket.poll()
	var state := player.socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not player.is_open:
		player.is_open = true
		_say(player, {"t": "quick", "v": TriominoOnlineServer.VERSION})
	while player.socket != null and player.socket.get_available_packet_count() > 0:
		_hear(player, bytes_to_var(player.socket.get_packet()), now)
	if player.socket == null:
		return
	if state == WebSocketPeer.STATE_CLOSED:
		_lost += 1
		_restart(player, now + 2.0)
	elif now >= player.plays_at:
		player.plays_at = INF
		player.sent_at = Time.get_ticks_msec()
		var action := TriominoBotPlayer.choose_action(
			{"grid": player.grid, "hand": player.hand, "definitions": _definitions},
			TriominoBotPlayer.Level.EASY, _rng
		)
		if action.type == "play":
			var cell: Vector3i = action.cell
			_say(player, {
				"t": "play", "piece": action.piece_id, "numbers": action.numbers, "cell": [cell.x, cell.y, cell.z],
			})
		else:
			_say(player, {"t": "draw"})


func _hear(player: Player, message: Dictionary, now: float) -> void:
	match message.t:
		"joined":
			player.id = message.you
		"rejected", "error":
			_refused += 1
			print(message.error)
		"events":
			if player.sent_at >= 0:
				_waits.append(Time.get_ticks_msec() - player.sent_at)
				player.sent_at = -1
			for event: Dictionary in message.events:
				_follow(player, event)
				if event.type == "round_ended":
					if player.id == 1:
						_matches += 1
					_say(player, {"t": "leave"})
					player.socket.poll()
					_restart(player, now + 0.5)
					return
			if player.order[player.turn] == player.id:
				player.plays_at = now + _think * _rng.randf_range(0.5, 1.5)


func _follow(player: Player, event: Dictionary) -> void:
	player.turn = event.get("turn_index", player.turn)
	match event.type:
		"round_started":
			player.hand = event.hand
			player.order = event.order
			player.turn = 0
			player.grid.clear()
		"placed":
			player.grid.place(event.cell, event.numbers)
			player.hand.erase(event.piece_id)
		"drawn":
			if event.player_id == player.id:
				player.hand.append(event.piece_id)


func _restart(player: Player, at: float) -> void:
	player.socket = null
	player.is_open = false
	player.plays_at = INF
	player.sent_at = -1
	player.starts_at = at


func _say(player: Player, message: Dictionary) -> void:
	player.socket.send_text(JSON.stringify(message))
