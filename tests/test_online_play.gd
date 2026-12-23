extends SceneTree

## Two complete copies of the game play each other through a real server.

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0
# Can be given, to run several copies of this test at once.
var _port := int((OS.get_cmdline_user_args() + PackedStringArray(["29746"]))[0])
var _ticket := "user://test_online_%d.dat" % _port
var _server := TriominoOnlineServer.new()
var _last_code := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 4
	_expect(_server.listen(_port, "127.0.0.1") == OK, "The server should start")
	_server.messages_per_second = 10000.0
	root.add_child(_server)
	var ana: Variant = _open_game("Ana")
	var rui: Variant = _open_game("Rui")
	await process_frame
	await _check_friends_table(ana, rui)
	await _check_quick_match(ana)
	await _check_hostile_connections()
	ana.free()
	_server.stop()
	await _check_no_server()
	if FileAccess.file_exists(_ticket):
		DirAccess.remove_absolute(_ticket)
	if _failures == 0:
		print("Online play tests passed.")
		quit()
	else:
		quit(1)


func _open_game(player_name: String) -> Variant:
	var main: Variant = MainScene.instantiate()
	main.settings.server_url = "ws://127.0.0.1:%d" % _port
	root.add_child(main)
	main.menus.name_edit.text = player_name
	return main


## Frees Rui's game at the end.
func _check_friends_table(ana: Variant, rui: Variant) -> void:
	rui.menus.room_code_edit.text = "WRONG"
	rui._join_online_table()
	await _until(func() -> bool: return rui.menus.current() == "friends", "A wrong code should return to the form")
	_expect(rui.menus._status.text == "There is no table with that code.", "A wrong code should be explained")

	ana._create_online_table()
	await _until(func() -> bool: return ana.menus.current() == "table", "Creating a table should show it")
	_expect(ana.menus._table_code.text == ana.online.code and ana.online.code.length() == 5, "The code should be shown")
	_expect(ana.menus.start_button.disabled, "Nobody can start alone")
	rui.menus.room_code_edit.text = " " + ana.online.code.to_lower()
	rui._join_online_table()
	await _until(func() -> bool: return ana.state.players.size() == 2 and rui.state.players.size() == 2, "Both should be seated")
	_expect(not ana.menus.start_button.disabled and rui.menus.start_button.disabled, "The host starts")

	ana.settings.match_length = 0
	ana._start_game()
	await _until(func() -> bool: return ana.state.game_started and rui.state.game_started, "The match should start for both")
	_expect(not ana.menus.visible and not rui.menus.visible, "Both should see the board")
	_expect(ana.menus.leave_note.text.contains("computer will play"), "Leaving should be explained")

	# Rui's connection dies in the middle, and later the whole app is closed.
	await _play_until(ana, rui, func() -> bool: return ana.board.placed_pieces.size() >= 5)
	rui.online._socket.close(-1)
	rui.online._on_closed()
	# A move sent just before may have been lost, so it may be played again.
	rui.set_meta("waiting_for", null)
	_expect(rui.menus.current() == "waiting", "Reconnecting should be shown")
	await _until(func() -> bool: return not rui.menus.visible, "The game should reconnect by itself")
	_check_same(ana, rui)

	rui.online.ticket_path = _ticket
	rui.online._write_ticket()
	rui.online._socket.close(-1)
	rui.online._opening = {}
	rui.free()
	rui = _open_game("Rui")
	rui.online.ticket_path = _ticket
	await process_frame
	_expect(rui.online.can_rejoin(), "The seat should be remembered after closing the app")
	rui._rejoin_online_table()
	await _until(func() -> bool: return rui.state.game_started and not rui.menus.visible, "The match should be found again")
	_check_same(ana, rui)

	rui.online._socket.close(-1)
	rui.online._on_closed()
	rui.menus.back()
	_expect(rui.menus.current() == "home" and rui.menus.rejoin_button.visible, "Giving up waiting should keep the seat")
	rui._rejoin_online_table()
	await _until(func() -> bool: return rui.state.game_started and not rui.menus.visible, "The seat should still be there")

	await _play_until(ana, rui, func() -> bool: return ana.menus.current() == "results" and rui.menus.current() == "results")
	_expect(ana.state.player_scores == rui.state.player_scores, "Both should end with the same scores")
	_expect(rui.menus.continue_button.text == "Back to the table", "Friends go back to their table")
	rui._continue_after_results()
	ana._continue_after_results()
	_expect(ana.menus.current() == "table" and rui.menus.current() == "table", "Both should be at the table again")

	# Ana starts again and leaves: the computer finishes for her.
	ana._start_game()
	await _until(func() -> bool: return rui.state.game_started and ana.state.game_started, "A second match should start")
	ana._leave_lobby()
	await _until(func() -> bool: return rui._absent_seats.size() == 1, "Rui should be told that Ana left")
	_expect(rui.state.game_started, "The match should go on")
	rui._leave_lobby()
	_expect(not rui.online.can_rejoin(), "A seat given up should be forgotten")
	await _until(func() -> bool: return _server.rooms.is_empty(), "The empty room should close")
	rui.free()


func _check_quick_match(ana: Variant) -> void:
	var rui: Variant = _open_game("Rui")
	await process_frame
	ana._find_quick_match()
	await _until(func() -> bool: return ana.online.is_queued, "The first player should wait")
	_expect(ana.menus.current() == "waiting", "Waiting should be shown")
	rui._find_quick_match()
	await _until(func() -> bool: return ana.state.game_started and rui.state.game_started, "Two strangers should be matched")
	_expect(not ana.state.players.values().has("Rui"), "Strangers should not see typed names")
	await _play_until(ana, rui, func() -> bool: return ana.menus.current() == "results" and rui.menus.current() == "results")
	_expect(ana.menus.continue_button.text == "Play again", "A quick match offers another one")
	ana._continue_after_results()
	await _until(func() -> bool: return ana.online.is_queued, "Play again should search again")
	ana.menus.back()
	_expect(ana.menus.current() == "home" and not ana.online.is_active(), "Back should cancel the search")
	rui._leave_lobby()
	await _until(func() -> bool: return _server.rooms.is_empty() and _server._queue.is_empty(), "Nothing should be left behind")
	rui.free()


## Whoever's turn it is plays through their own screen, with what they can see.
func _play_until(ana: Variant, rui: Variant, is_done: Callable) -> void:
	for step in 4000:
		if is_done.call():
			return
		for main in [ana, rui]:
			if not main.state.game_started or not main._is_local_turn():
				continue
			if main.has_meta("waiting_for") and main.get_meta("waiting_for") == _progress(main):
				continue
			main.set_meta("waiting_for", _progress(main))
			var moves: Array = []
			for piece_id in main.state.remaining_piece_ids(main._my_id()):
				var fits: Dictionary = main.board.grid.fitting_cells(main.engine.numbers_of(piece_id))
				for cell in fits:
					moves.append([piece_id, fits[cell], cell])
			if moves.is_empty():
				main._draw_from_well()
			else:
				var move: Array = moves[_rng.randi_range(0, moves.size() - 1)]
				main._on_board_placement_requested(move[0], move[1], move[2])
		await process_frame
	_expect(false, "The match got stuck")


func _progress(main: Variant) -> Array:
	return [main.board.placed_pieces.size(), main.state.well_piece_count, main.state.matches_completed]


func _check_same(ana: Variant, rui: Variant) -> void:
	_expect(ana.board.grid.tiles == rui.board.grid.tiles, "Both boards should be the same")
	_expect(ana.state.player_scores == rui.state.player_scores, "Both should have the same scores")
	_expect(ana.state.current_player_id() == rui.state.current_player_id(), "Both should agree on the turn")
	for seat_id in ana.state.player_order:
		_expect(
			ana.state.remaining_piece_count(seat_id) == rui.state.remaining_piece_count(seat_id),
			"Both should count the same tiles"
		)


func _check_hostile_connections() -> void:
	_server.messages_per_second = 10.0
	var too_old := await _talk([JSON.stringify({"t": "create", "v": 0})])
	_expect(too_old.contains("Update the game"), "An old version should be told to update")
	await _talk([JSON.stringify({"t": "resume", "v": 1, "code": 5, "token": []})])
	await _talk(["", "{", "[]", "null", "{}", JSON.stringify({"t": "join", "v": 1, "code": {}})])
	await _talk(["x".repeat(3000)])
	var flood: Array = []
	flood.resize(60)
	flood.fill("{}")
	await _talk(flood)
	_expect(_last_code == 1008, "A flood should be cut off")
	# The first one aborts Godot's own WebSocket server.
	for request in ["GET /", "GET / HTTP/1.1", "\u0001\u00ff", "x".repeat(5000)]:
		var reply := await _ask(request + "\r\n\r\n")
		_expect(reply.contains(" 400 ") or reply.contains(" 431 "), "A bad request should be refused: %s" % request.left(20))
	_expect((await _ask("GET /health HTTP/1.1\r\n\r\n")).contains(" 200 OK"), "Hosting should be able to check the server")
	await _until(func() -> bool: return _server._connections.is_empty(), "Bad connections should all be closed")
	_expect(_server.rooms.is_empty(), "Bad connections should not leave rooms")


## Sends raw messages and returns what came back until the server hung up.
func _talk(messages: Array) -> String:
	var socket := WebSocketPeer.new()
	socket.connect_to_url("ws://127.0.0.1:%d" % _port)
	var is_sent := false
	var answer := ""
	for frame in 40:
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and not is_sent:
			is_sent = true
			for message in messages:
				socket.send_text(message)
		while socket.get_available_packet_count() > 0:
			answer += str(bytes_to_var(socket.get_packet()))
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			break
		await process_frame
	_last_code = socket.get_close_code()
	socket.close(-1)
	return answer


## Sends plain bytes and returns the answer.
func _ask(request: String) -> String:
	var stream := StreamPeerTCP.new()
	stream.connect_to_host("127.0.0.1", _port)
	var is_sent := false
	for frame in 200:
		stream.poll()
		if stream.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if not is_sent:
				is_sent = true
				stream.put_data(request.to_utf8_buffer())
			if stream.get_available_bytes() > 0:
				return stream.get_utf8_string(stream.get_available_bytes())
		await process_frame
	return ""


func _check_no_server() -> void:
	var main: Variant = _open_game("Ana")
	await process_frame
	main._create_online_table()
	await _until(func() -> bool: return main.menus.current() == "friends", "Without a server the form should come back")
	_expect(main.menus._status.text.begins_with("Could not reach"), "The problem should be explained")
	main.free()


func _until(condition: Callable, message: String) -> void:
	var end := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < end:
		if condition.call():
			return
		await process_frame
	_expect(false, message)


func _expect(condition: bool, message: String) -> void:
	if not condition and _failures == 0:
		# Everything after the first problem would fail too, slowly.
		_failures += 1
		printerr("FAIL: " + message)
		quit(1)
