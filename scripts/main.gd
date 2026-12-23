extends Control

## Connects the parts: the referee, the network, this player's copy of the game
## and the screens. Rules live in match_engine.gd, looks in game_hud.gd and
## menus.gd.

const PieceScene := preload("res://scripts/triomino_piece.gd")
const LobbyCodeScript := preload("res://scripts/lobby_code.gd")
const PieceCatalogScript := preload("res://scripts/piece_catalog.gd")
const GameStateScript := preload("res://scripts/game_state.gd")
const BACK_REPEAT_MSEC := 250

const TRAY_TILE_SIDE := 100.0
const MAX_PIECE_NUMBER := 5
const GAME_PORT := 28745
const MAX_PLAYERS := 4
const BOT_THINKING_SECONDS := 1.3
# How long a quick match looks for a person before suggesting the computer.
const QUICK_PATIENCE_SECONDS := 15.0
const HURRY_SECONDS := 10.0
# The screen is laid out for this size on a computer, and grows with the window.
const DESKTOP_SIZE := Vector2(1280, 800)
const PORTRAIT_WIDTH := 412.0
const SMALLEST_PHONE_WIDTH := 360.0

@onready var network: TriominoMultiplayerSession = $MultiplayerSession
@onready var board: TriominoBoard = $Board

var settings := TriominoSettings.new()
var sounds: TriominoSounds
var hud: TriominoGameHud
var menus: TriominoMenus
var tutorial: TriominoTutorial
## Keeps every screen clear of camera holes and rounded corners.
var safe_area := MarginContainer.new()
var last_back_msec := -BACK_REPEAT_MSEC
var layout_queued := false
var game_event_queue: Array[Dictionary] = []
var game_event_active := false

var state: TriominoGameState = GameStateScript.new()
# The referee. Only the host's copy is used; everyone else follows `state`.
var engine := TriominoMatchEngine.new()
var bot_levels: Dictionary = {}
var online := TriominoOnlineClient.new()
var saved_match := TriominoSavedMatch.new()
var bot_rng := RandomNumberGenerator.new()
var bot_turn_token := 0
var piece_definitions: Array[Array] = []
var tray_pieces: Dictionary = {}
var selected_tray_piece: TriominoPiece
var total_score := 0
var local_display_name := ""
var network_port := GAME_PORT
var _was_local_turn := false
var _is_match_over := false
var _was_hurried := false
var _absent_seats: Dictionary = {}


func _ready() -> void:
	TranslationServer.set_locale(settings.language)
	settings.changed.connect(_on_settings_changed)
	_build_screens()
	get_window().size_changed.connect(_update_scale)
	hud.resized.connect(_queue_layout)
	piece_definitions = PieceCatalogScript.generate_complete_set(MAX_PIECE_NUMBER)
	_build_piece_tray()
	_connect_ui_signals()
	_connect_network_signals()
	_connect_online_signals()
	menus.address_edit.text = _find_lan_ipv4()
	_set_game_controls_enabled(false)
	menus.offer_resume(saved_match.exists())
	menus.offer_rejoin(online.can_rejoin())
	_update_scale()


func _build_screens() -> void:
	theme.default_font = TriominoStyle.rounder_font()
	add_child(TriominoStyle.table_glow())
	sounds = TriominoSounds.new(settings)
	add_child(sounds)
	safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(safe_area)
	hud = TriominoGameHud.new(board)
	safe_area.add_child(hud)
	safe_area.add_child(hud.fx_layer)
	menus = TriominoMenus.new(settings)
	safe_area.add_child(menus)


func _connect_ui_signals() -> void:
	board.placement_requested.connect(_on_board_placement_requested)
	board.placement_rejected.connect(_on_placement_rejected)
	hud.draw_button.pressed.connect(_draw_from_well)
	hud.menu_button.pressed.connect(menus.open.bind("pause"))
	menus.solo_requested.connect(_start_solo_match)
	menus.resume_requested.connect(_resume_solo_match)
	menus.host_requested.connect(_host_lobby)
	menus.join_requested.connect(_join_lobby)
	menus.start_requested.connect(_start_game)
	menus.leave_requested.connect(_leave_lobby)
	menus.continue_requested.connect(_continue_after_results)
	menus.tutorial_requested.connect(_open_tutorial)
	menus.quit_requested.connect(_quit_on_phone)


func _connect_network_signals() -> void:
	network.connection_succeeded.connect(_on_connected_to_server)
	network.connection_failed_event.connect(_on_connection_failed)
	network.server_disconnected_event.connect(_on_server_disconnected)
	network.peer_disconnected_event.connect(_on_peer_disconnected)
	network.register_player_requested.connect(_on_register_player_requested)
	network.lobby_state_received.connect(_apply_lobby_state)
	network.join_rejected.connect(_on_join_rejected)
	network.round_started_received.connect(_apply_round_started)
	network.play_requested.connect(_process_play_request)
	network.move_rejected.connect(_on_move_rejected)
	network.placement_received.connect(_apply_placement)
	network.match_ended_received.connect(_apply_match_ended)
	network.player_state_received.connect(_apply_player_state)
	network.draw_from_well_requested.connect(_process_draw_from_well_requested)
	network.turn_passed_received.connect(_apply_turn_passed)
	network.piece_drawn_received.connect(_apply_piece_drawn)


func _connect_online_signals() -> void:
	online.url = settings.server_url
	add_child(online)
	menus.quick_match_requested.connect(_find_quick_match)
	menus.online_table_requested.connect(_create_online_table)
	menus.online_join_requested.connect(_join_online_table)
	menus.rejoin_requested.connect(_rejoin_online_table)
	menus.waiting_action_requested.connect(_on_waiting_action)
	online.queued.connect(_on_online_queued)
	online.room_changed.connect(_on_online_room_changed)
	online.events_received.connect(_on_online_events)
	online.snapshot_received.connect(_on_online_snapshot)
	online.move_rejected.connect(_on_move_rejected)
	online.connection_lost.connect(_on_online_connection_lost)
	online.failed.connect(func(reason: String) -> void: _leave_lobby(tr(reason)))


func _on_settings_changed() -> void:
	if TranslationServer.get_locale() != settings.language:
		TranslationServer.set_locale(settings.language)
		_update_game_ui()
	online.url = settings.server_url


## Phones report how dense their screen is. A computer window has no such
## number, so there the layout grows with the window.
func _update_scale() -> void:
	var window := get_window()
	var window_size := Vector2(window.size)
	if window_size.x <= 0.0 or window_size.y <= 0.0:
		return
	var factor := 1.0
	if OS.has_feature("mobile"):
		factor = minf(
			DisplayServer.screen_get_scale(), minf(window_size.x, window_size.y) / SMALLEST_PHONE_WIDTH
		)
		_update_safe_area(window_size, factor)
	elif window_size.y > window_size.x:
		factor = window_size.x / PORTRAIT_WIDTH
	else:
		factor = maxf(1.0, minf(window_size.x / DESKTOP_SIZE.x, window_size.y / DESKTOP_SIZE.y))
	window.content_scale_factor = factor


func _update_safe_area(window_size: Vector2, factor: float) -> void:
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if not safe.has_area():
		return
	var insets := {
		"margin_left": safe.position.x, "margin_top": safe.position.y,
		"margin_right": window_size.x - safe.end.x, "margin_bottom": window_size.y - safe.end.y,
	}
	for side in insets:
		safe_area.add_theme_constant_override(side, int(maxf(0.0, insets[side]) / factor))


func _queue_layout() -> void:
	if layout_queued:
		return
	layout_queued = true
	(func() -> void:
		layout_queued = false
		_rebuild_player_cards()
	).call_deferred()


func _notification(what: int) -> void:
	# Godot on Android reports one press of Back twice, sometimes a frame apart.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and Time.get_ticks_msec() - last_back_msec >= BACK_REPEAT_MSEC:
		last_back_msec = Time.get_ticks_msec()
		_go_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			_go_back()
		KEY_F11:
			TriominoMenus.toggle_fullscreen()
		KEY_R:
			_rotate_selected_piece()
		KEY_C:
			board.reset_view()
		_:
			return
	get_viewport().set_input_as_handled()


## The phone's Back button, or Escape.
func _go_back() -> void:
	if tutorial != null:
		_close_tutorial()
	elif menus.visible:
		menus.back()
	else:
		menus.open("pause")


func _quit_on_phone() -> void:
	if OS.has_feature("mobile"):
		get_tree().quit()


func _open_tutorial() -> void:
	tutorial = TriominoTutorial.new(sounds)
	tutorial.skipped.connect(_close_tutorial)
	tutorial.finished.connect(_on_tutorial_finished)
	safe_area.add_child(tutorial)


func _on_tutorial_finished() -> void:
	settings.change("tutorial_done", true)
	_close_tutorial()
	if not state.game_started:
		menus.go_home()
		menus.open("solo")


func _close_tutorial() -> void:
	tutorial.queue_free()
	tutorial = null


func _build_piece_tray() -> void:
	for piece_id in piece_definitions.size():
		var piece := PieceScene.new() as TriominoPiece
		piece.configure(piece_id, PieceCatalogScript.typed_numbers(piece_definitions[piece_id]), TRAY_TILE_SIDE)
		piece.visible = false
		piece.selected.connect(_on_tray_piece_selected)
		piece.turn_requested.connect(_rotate_selected_piece)
		hud.add_tile(piece)
		tray_pieces[piece_id] = piece


func _on_tray_piece_selected(piece: TriominoPiece) -> void:
	if not state.game_started or piece == selected_tray_piece:
		return
	if not _is_local_turn():
		_show_message(tr("Wait for your turn"), tr("%s is playing.") % state.current_player_name())
		return
	if not state.remaining_piece_ids(_my_id()).has(piece.piece_id):
		return
	_deselect_piece()
	# The player has moved on, so older news can go.
	game_event_queue.clear()
	selected_tray_piece = piece
	piece.set_selected(true)
	board.select_piece(piece.piece_id, piece.numbers)
	sounds.play("tap")
	if board.placed_pieces.is_empty():
		_show_message(tr("Good start"), tr("Tap the middle of the table."))
	elif piece.can_play_anywhere:
		_show_message(tr("Where to?"), tr("Tap a glowing spot, or drag the tile there."))
	else:
		_show_message(tr("That one doesn't fit"), tr("Pick a bright tile, or draw."), TriominoStyle.RED)


func _deselect_piece() -> void:
	if selected_tray_piece != null:
		selected_tray_piece.set_selected(false)
	selected_tray_piece = null
	board.clear_selection()


## Only for looks: a tile turns by itself to fit the spot it is played on.
func _rotate_selected_piece() -> void:
	if selected_tray_piece == null or not _is_local_turn():
		return
	selected_tray_piece.rotate_numbers_clockwise()
	board.select_piece(selected_tray_piece.piece_id, selected_tray_piece.numbers)
	sounds.play("turn")


func _draw_from_well() -> void:
	if not state.game_started or not _is_local_turn():
		return
	if state.player_current_turn_draws >= TriominoMatchEngine.MAX_DRAWS:
		return
	hud.draw_button.disabled = true
	if online.is_joined():
		online.send_draw()
	else:
		network.send_draw_from_well_request()


func _on_placement_rejected() -> void:
	sounds.play("wrong")
	_show_message(tr("It doesn't fit there"), tr("Tap a glowing spot."), TriominoStyle.RED)


# --- Lobby --------------------------------------------------------------------


func _host_lobby() -> void:
	var cleaned_name := _clean_display_name(menus.name_edit.text)
	if cleaned_name.is_empty():
		menus.show_status(tr("Enter your name first."))
		return
	var lobby_code: String = LobbyCodeScript.encode(menus.address_edit.text.strip_edges(), network_port)
	if lobby_code.is_empty():
		menus.show_status(tr("Enter a valid address, such as 192.168.1.20."))
		return
	var error := network.host(network_port, MAX_PLAYERS)
	if error != OK:
		menus.show_status(tr("Could not create a table (error %d).") % error)
		return
	local_display_name = cleaned_name
	state.create_host(cleaned_name)
	menus.lobby_code_edit.text = lobby_code
	menus.show_status(tr("Waiting for friends to join."))
	menus.open("table")
	_refresh_lobby_ui()


func _join_lobby() -> void:
	var cleaned_name := _clean_display_name(menus.name_edit.text)
	if cleaned_name.is_empty():
		menus.show_status(tr("Enter your name first."))
		return
	var decoded: Dictionary = LobbyCodeScript.decode(menus.lobby_code_edit.text)
	if not decoded.ok:
		menus.show_status(tr(decoded.error))
		return
	var error := network.join(decoded.address, decoded.port)
	if error != OK:
		menus.show_status(tr("Could not connect (error %d).") % error)
		return
	local_display_name = cleaned_name
	state.session_active = true
	menus.show_status(tr("Connecting…"))
	menus.open("table")
	_refresh_lobby_ui()


func _on_connected_to_server() -> void:
	network.send_register_player(local_display_name)


func _on_register_player_requested(peer_id: int, requested_name: String) -> void:
	if not multiplayer.is_server():
		return
	if engine.is_match_active():
		network.reject_join_for(peer_id, "This lobby already has a match in progress.")
		return
	if state.players.size() >= MAX_PLAYERS and not state.players.has(peer_id):
		network.reject_join_for(peer_id, "The lobby is full.")
		return
	var unique_name := _make_unique_name(_clean_display_name(requested_name))
	if unique_name.is_empty():
		unique_name = "Player %d" % peer_id
	state.register_player(peer_id, unique_name)
	network.broadcast_lobby_state(state.players, state.player_order, state.player_wins)


func _on_join_rejected(reason: String) -> void:
	_leave_lobby(tr(reason))


func _apply_lobby_state(new_players: Dictionary, new_order: Array[int], new_wins: Dictionary) -> void:
	state.apply_lobby(new_players, new_order, new_wins)
	menus.show_status(
		tr("Start when everyone is here.") if multiplayer.is_server() else tr("You're in.")
	)
	_refresh_lobby_ui()


func _start_game() -> void:
	if online.is_joined():
		online.send_start(settings.match_length == 1)
		return
	if multiplayer.is_server() and state.session_active and state.players.size() >= 2:
		_begin_match()


func _begin_match() -> void:
	var target := (
		TriominoMatchEngine.CLASSIC_TARGET if settings.match_length == 1 else TriominoMatchEngine.QUICK_MATCH
	)
	_publish(engine.start_match(state.player_order, target))


func _start_solo_match() -> void:
	_seat_solo_players(settings.opponents + 1, settings.level)
	_begin_match()


func _seat_solo_players(bot_count: int, level: int) -> void:
	local_display_name = _clean_display_name(settings.player_name)
	if local_display_name.is_empty():
		local_display_name = tr("You")
	state.create_host(local_display_name)
	bot_levels.clear()
	for index in bot_count:
		var bot_id := index + 2
		state.register_player(bot_id, tr("Bot %d") % (index + 1))
		bot_levels[bot_id] = level


func _resume_solo_match() -> void:
	var level := saved_match.restore(engine)
	if level < 0:
		menus.offer_resume(false)
		return
	_seat_solo_players(engine.order.size() - 1, level)
	if engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
		_publish(engine.start_next_round())
		return
	state.begin_round(engine.order, engine.scores, engine.hands, engine.well_count())
	state.current_turn_index = engine.turn_index
	state.player_current_turn_draws = engine.draws_this_turn
	_show_match()
	for cell: Vector3i in engine.grid.tiles:
		_put_back_tile(cell, engine.grid.tiles[cell])
	_update_game_ui()
	_queue_game_event(tr("Welcome back!"), "", TriominoStyle.SUN)
	_schedule_bot_turn()


func _put_back_tile(cell: Vector3i, numbers: Array) -> void:
	var typed := PieceCatalogScript.typed_numbers(numbers)
	board.commit_network_piece(engine.piece_id_of(typed), typed, cell)


## Saves the match against the computer, or forgets it once it is over.
func _save_solo_match() -> void:
	if bot_levels.is_empty():
		return
	if engine.is_match_active():
		saved_match.store(engine, bot_levels.values()[0])
	else:
		saved_match.clear()
	menus.offer_resume(engine.is_match_active())


# --- The host's referee -------------------------------------------------------


## Sends the referee's events to every player, then lets a computer opponent
## move if it is next.
func _publish(result: Dictionary) -> void:
	for event: Dictionary in result.events:
		match event.type:
			"round_started":
				network.broadcast_round_started(
					event.order, event.scores, event.hands, event.well_count, event.round, event.target
				)
			"placed":
				network.broadcast_placement(
					event.player_id, event.piece_id, event.numbers, event.cell,
					event.breakdown, event.scores, event.turn_index
				)
			"drawn":
				network.broadcast_piece_drawn(event.player_id, event.piece_id, event.well_count)
			"passed":
				network.broadcast_turn_passed(event.player_id, event.turn_index, event.scores, event.penalty)
			"player_left":
				network.broadcast_player_state(
					state.players, event.order, event.scores, state.player_wins, event.turn_index,
					state.game_started, event.draws_this_turn, event.well_count
				)
			"round_ended":
				network.broadcast_match_ended(_result_with_wins(event))
	_save_solo_match()
	_schedule_bot_turn()


func _result_with_wins(event: Dictionary) -> Dictionary:
	var result := event.duplicate()
	var updated_wins := state.player_wins.duplicate()
	for winner_id in event.match_winner_ids:
		updated_wins[winner_id] = int(updated_wins.get(winner_id, 0)) + 1
	result["wins"] = updated_wins
	return result


func _schedule_bot_turn() -> void:
	bot_turn_token += 1
	if not bot_levels.has(engine.current_player()) or not is_inside_tree():
		return
	var token := bot_turn_token
	await get_tree().create_timer(BOT_THINKING_SECONDS).timeout
	# Anything that happened meanwhile (leaving, a new match) cancels this turn.
	if token == bot_turn_token:
		_play_bot_turn()


func _play_bot_turn() -> void:
	var bot_id := engine.current_player()
	var action := TriominoBotPlayer.choose_action(engine.view_for(bot_id), bot_levels[bot_id], bot_rng)
	if action.type == "play":
		_publish(engine.play(bot_id, action.piece_id, action.numbers, action.cell))
	else:
		_publish(engine.draw(bot_id))


func _process_play_request(peer_id: int, piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	_publish_or_reject(peer_id, engine.play(peer_id, piece_id, numbers, cell))


func _process_draw_from_well_requested(peer_id: int) -> void:
	_publish_or_reject(peer_id, engine.draw(peer_id))


func _publish_or_reject(peer_id: int, result: Dictionary) -> void:
	if result.ok:
		_publish(result)
	else:
		network.reject_move_for(peer_id, result.error)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not state.players.has(peer_id):
		return
	var player_name := str(state.players[peer_id])
	state.remove_player(peer_id)
	if engine.is_match_active():
		_publish(engine.remove_player(peer_id))
		_queue_game_event(
			tr("%s left") % player_name, tr("Their tiles can be drawn again."), TriominoStyle.RED
		)
	else:
		network.broadcast_player_state(
			state.players, state.player_order, state.player_scores, state.player_wins,
			state.current_turn_index, state.game_started, 0, state.well_piece_count
		)


# --- Events from the host -----------------------------------------------------


func _apply_round_started(
	new_order: Array[int],
	fresh_scores: Dictionary,
	fresh_trays: Dictionary,
	well_piece_count: int,
	round_number: int = 1,
	target_score: int = 0
) -> void:
	state.begin_round(new_order, fresh_scores, fresh_trays, well_piece_count)
	_show_match()
	_update_game_ui()
	_queue_game_event(
		tr("Round %d") % round_number if target_score > 0 else tr("Here we go!"),
		tr("You drew the highest tile, so you start.") if _is_local_turn()
		else tr("%s drew the highest tile and starts.") % state.current_player_name(),
		TriominoStyle.SUN
	)


func _show_match() -> void:
	if online.is_joined():
		menus.leave_note.text = "You can't come back to it. The computer will play for you."
	elif bot_levels.is_empty():
		menus.leave_note.text = "You can't come back to it."
	else:
		menus.leave_note.text = "It's saved. You can continue it later."
	menus.close()
	_reset_board_and_tray()
	_set_game_controls_enabled(true)


func _on_board_placement_requested(piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	if not state.game_started or not _is_local_turn():
		return
	if online.is_joined():
		online.send_play(piece_id, numbers, cell)
	else:
		network.send_play_request(piece_id, numbers, cell)


func _on_move_rejected(reason: String) -> void:
	sounds.play("wrong")
	_queue_game_event(tr("Try another move"), tr(reason), TriominoStyle.RED)
	_update_draw_button()


func _apply_placement(
	peer_id: int,
	piece_id: int,
	numbers: Array[int],
	cell: Vector3i,
	score_breakdown: Dictionary,
	updated_scores: Dictionary,
	next_turn: int
) -> void:
	if not state.apply_placement(peer_id, piece_id, updated_scores, next_turn):
		return
	board.commit_network_piece(piece_id, numbers, cell)
	_deselect_piece()
	if peer_id == _my_id():
		var placed_piece: TriominoPiece = tray_pieces[piece_id]
		placed_piece.set_available(false)
		placed_piece.visible = false
	var bonus := int(score_breakdown.bonus)
	sounds.play("bonus" if bonus > 0 else "place")
	sounds.vibrate(25)
	var details: Array[String] = []
	if bonus > 0:
		details.append("%s! +%d" % [tr(score_breakdown.bonus_label.capitalize()), bonus])
	var draw_penalty := int(score_breakdown.get("draw_penalty", 0))
	if draw_penalty > 0:
		details.append(tr("%d for drawing") % -draw_penalty)
	_update_game_ui()
	_queue_game_event(
		"%s: %+d" % [_shown_name(peer_id), int(score_breakdown.total)],
		"  •  ".join(details),
		TriominoStyle.SUN if int(score_breakdown.total) >= 0 else TriominoStyle.RED
	)
	_punch_card(peer_id)


func _apply_piece_drawn(peer_id: int, piece_id: int, well_piece_count: int) -> void:
	if piece_id < 0:
		piece_id = state.next_hidden_id(peer_id)
	state.add_piece_to_tray(peer_id, piece_id)
	state.well_piece_count = well_piece_count
	state.player_current_turn_draws += 1
	sounds.play("draw")
	var is_local := peer_id == _my_id()
	if is_local:
		var drawn_piece: TriominoPiece = tray_pieces[piece_id]
		drawn_piece.visible = true
		drawn_piece.set_available(state.game_started)
		_sync_tray_order()
	_update_game_ui()
	_queue_game_event(
		tr("You drew a tile") if is_local else tr("%s drew a tile") % _shown_name(peer_id),
		tr("%d points") % (-5 * state.player_current_turn_draws),
		TriominoStyle.MINT
	)
	_animate_draw.call_deferred(peer_id, piece_id)


func _apply_turn_passed(
	peer_id: int,
	next_turn: int,
	updated_scores: Dictionary,
	penalty_points: int
) -> void:
	state.apply_turn_pass(updated_scores, next_turn)
	_deselect_piece()
	_update_game_ui()
	_queue_game_event(
		tr("You can't play") if peer_id == _my_id()
		else tr("%s can't play") % _shown_name(peer_id),
		tr("Three draws and no luck: %d points.") % -penalty_points if penalty_points > 0
		else tr("There are no tiles left to draw."),
		TriominoStyle.RED
	)
	if penalty_points > 0:
		_punch_card(peer_id)


func _apply_match_ended(result: Dictionary) -> void:
	var updated_scores: Dictionary = result.get("scores", {})
	var match_over: bool = result.get("match_over", true)
	_is_match_over = match_over
	state.apply_round_result(updated_scores, result.get("wins", {}), match_over)
	_deselect_piece()
	_set_game_controls_enabled(false)
	total_score = int(updated_scores.get(_my_id(), 0))
	_rebuild_player_cards()
	if tutorial != null:
		_close_tutorial()

	var winner_ids: Array = result.get("match_winner_ids", [])
	var local_won := winner_ids.has(_my_id())
	var title := tr("Round %d is over") % int(result.get("round", 1))
	if match_over and winner_ids.size() > 1:
		title = tr("It's a tie!")
	elif match_over:
		title = tr("You win!") if local_won else tr("%s wins!") % _shown_name(winner_ids[0])
	sounds.play("win" if match_over and local_won else "your_turn")
	menus.show_results(title, _result_summary(result), _result_rows(result))

	var is_host := _is_host()
	var is_with_friends := bot_levels.is_empty() and not _is_quick_match()
	if not match_over:
		menus.continue_button.text = "Next round" if is_host else "Waiting for the host…"
	else:
		menus.continue_button.text = "Back to the table" if is_with_friends else "Play again"
	menus.continue_button.disabled = not match_over and not is_host
	menus.results_home_button.text = "Leave" if is_with_friends else "Home"
	_refresh_lobby_ui()


func _continue_after_results() -> void:
	if online.is_joined() and not _is_match_over:
		online.send_next_round()
	elif _is_quick_match():
		_leave_lobby()
		_find_quick_match()
	elif online.is_joined():
		menus.open_only("table")
		_refresh_lobby_ui()
	elif multiplayer.is_server() and engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
		_publish(engine.start_next_round())
	elif not bot_levels.is_empty():
		_begin_match()
	else:
		menus.open_only("table")
		_refresh_lobby_ui()


func _result_summary(result: Dictionary) -> String:
	match result.get("end_reason", ""):
		"empty_tray":
			var finisher_id := int(result.get("round_winner_id", -1))
			var adjustments: Dictionary = result.get("score_adjustments", {})
			var from_others := int(adjustments.get(finisher_id, 0)) - 25
			if finisher_id == _my_id():
				return tr("You went out: +25, plus %d from the other hands.") % from_others
			return tr("%s went out: +25, plus %d from the other hands.") % [_shown_name(finisher_id), from_others]
		"blocked":
			return tr("Nobody can move. Everyone loses what is left in their hand.")
		"opponents_left":
			return tr("Everyone else left.")
	return ""


func _result_rows(result: Dictionary) -> Array[Dictionary]:
	var scores: Dictionary = result.get("scores", {})
	var left: Dictionary = result.get("remaining_values", {})
	var winner_ids: Array = result.get("match_winner_ids", [])
	var rows: Array[Dictionary] = []
	for index in state.player_order.size():
		var peer_id := state.player_order[index]
		rows.append({
			"index": index, "name": _shown_name(peer_id), "score": int(scores.get(peer_id, 0)),
			"left": int(left.get(peer_id, 0)), "winner": winner_ids.has(peer_id),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.score > b.score if a.score != b.score else a.index < b.index
	)
	return rows


func _apply_player_state(
	new_players: Dictionary,
	new_order: Array[int],
	new_scores: Dictionary,
	new_wins: Dictionary,
	new_turn_index: int,
	round_in_progress: bool,
	draws_this_turn: int,
	well_piece_count: int
) -> void:
	state.apply_player_snapshot(
		new_players,
		new_order,
		new_scores,
		new_wins,
		new_turn_index,
		round_in_progress,
		draws_this_turn,
		well_piece_count
	)
	_refresh_lobby_ui()
	_update_game_ui()


func _on_connection_failed() -> void:
	_leave_lobby(tr("Could not connect. Check the code, and that you are on the same Wi-Fi."))


func _on_server_disconnected() -> void:
	_leave_lobby(tr("The host left."))


## Back to the home screen, or to the friends screen when there is a reason to
## show.
func _leave_lobby(reason: String = "") -> void:
	var was_on_wifi := network.is_connected_to_others()
	network.close()
	online.leave()
	hud.turn_left = -1.0
	state.clear()
	engine.reset()
	bot_levels.clear()
	bot_turn_token += 1
	game_event_queue.clear()
	_reset_board_and_tray()
	_set_game_controls_enabled(false)
	menus.show_status(reason)
	menus.offer_rejoin(online.can_rejoin())
	menus.go_home()
	if not reason.is_empty():
		menus.open("friends")
		if was_on_wifi:
			menus.open("wifi")


# --- Online -------------------------------------------------------------------


func _find_quick_match() -> void:
	online.find_match()
	menus.show_waiting("Connecting…")


func _create_online_table() -> void:
	var player_name := _clean_display_name(menus.name_edit.text)
	if player_name.is_empty():
		menus.show_status(tr("Enter your name first."))
		return
	online.create_table(player_name)
	menus.show_waiting("Connecting…")


func _join_online_table() -> void:
	var player_name := _clean_display_name(menus.name_edit.text)
	if player_name.is_empty():
		menus.show_status(tr("Enter your name first."))
		return
	var code := menus.room_code_edit.text.to_upper().replace(" ", "").replace("-", "")
	if code.is_empty():
		menus.show_status(tr("Enter the code of the table."))
		return
	online.join_table(code, player_name)
	menus.show_waiting("Connecting…")


func _rejoin_online_table() -> void:
	menus.show_waiting("Connecting…")
	online.rejoin()


func _on_online_queued() -> void:
	menus.show_waiting("Looking for someone to play…")
	var search := online.search_id
	await get_tree().create_timer(QUICK_PATIENCE_SECONDS).timeout
	if online.is_queued and online.search_id == search:
		menus.show_waiting("Nobody is free yet. Still looking…", "Play the computer instead")


func _on_waiting_action() -> void:
	if online.is_joined():
		online.send_back()
	else:
		_leave_lobby()
		menus.open("solo")


func _on_online_room_changed(room: Dictionary) -> void:
	state.session_active = true
	menus.show_status("")
	var names: Dictionary = {}
	var order: Array[int] = []
	var wins: Dictionary = {}
	for seat: Dictionary in room.seats:
		names[seat.id] = tr(seat.name) if room.quick else seat.name
		wins[seat.id] = seat.wins
		order.append(seat.id)
	if room.in_match:
		_announce_absences(room.seats)
		state.players = names
	else:
		state.apply_lobby(names, order, wins)
		if not room.quick and menus.current() != "results":
			menus.open_only("table")
		elif room.quick and menus.current() == "waiting" and room.is_over:
			# The match ended while this player was away, and there is nothing to return to.
			_leave_lobby(tr("That match is over."))
			return
	_refresh_lobby_ui()
	_refresh_online_overlay()


func _announce_absences(seats: Array) -> void:
	for seat: Dictionary in seats:
		var is_absent: bool = seat.computer or not seat.connected
		if seat.id == online.seat_id or is_absent == _absent_seats.has(seat.id):
			continue
		if is_absent:
			_absent_seats[seat.id] = true
			_queue_game_event(
				tr("%s left") % _shown_name(seat.id) if seat.computer
				else tr("%s lost connection") % _shown_name(seat.id),
				tr("The computer plays for them.") if seat.computer
				else tr("The computer plays for them until they return."),
				TriominoStyle.LILAC
			)
		else:
			_absent_seats.erase(seat.id)
			_queue_game_event(tr("%s is back") % _shown_name(seat.id), "", TriominoStyle.MINT)


func _on_online_events(events: Array) -> void:
	for event: Dictionary in events:
		match event.type:
			"round_started":
				_absent_seats.clear()
				_apply_round_started(
					PieceCatalogScript.typed_numbers(event.order), event.scores,
					TriominoGameState.trays_with_hidden(online.seat_id, event.hand, event.hand_counts),
					event.well_count, event.round, event.target
				)
			"placed":
				_apply_placement(
					event.player_id, event.piece_id, PieceCatalogScript.typed_numbers(event.numbers),
					event.cell, event.breakdown, event.scores, event.turn_index
				)
			"drawn":
				_apply_piece_drawn(event.player_id, event.piece_id, event.well_count)
			"passed":
				_apply_turn_passed(event.player_id, event.turn_index, event.scores, event.penalty)
			"round_ended":
				_apply_match_ended(event)
	_was_hurried = false
	_refresh_online_overlay()


## The whole match as it is now, after coming back to it.
func _on_online_snapshot(snapshot: Dictionary) -> void:
	for seat_id in snapshot.names:
		state.players[seat_id] = tr(snapshot.names[seat_id]) if snapshot.quick else snapshot.names[seat_id]
	state.begin_round(
		PieceCatalogScript.typed_numbers(snapshot.order), snapshot.scores,
		TriominoGameState.trays_with_hidden(online.seat_id, snapshot.hand, snapshot.hand_counts),
		snapshot.well_count
	)
	state.current_turn_index = snapshot.turn_index
	state.player_current_turn_draws = snapshot.draws
	_absent_seats.clear()
	_show_match()
	for tile in snapshot.placed:
		_put_back_tile(tile[0], tile[1])
	_update_game_ui()
	if not snapshot.result.is_empty():
		_apply_match_ended(snapshot.result)
	else:
		_queue_game_event(tr("Welcome back!"), "", TriominoStyle.SUN)
	_refresh_online_overlay()


func _on_online_connection_lost() -> void:
	hud.turn_left = -1.0
	_deselect_piece()
	if menus.current() != "results":
		menus.show_waiting("Reconnecting…")


func _refresh_online_overlay() -> void:
	if not state.game_started:
		return
	if online.is_away():
		menus.show_waiting("The computer is playing for you.", "I'm back", false)
	elif menus.current() == "waiting":
		menus.close()


func _is_quick_match() -> bool:
	return online.is_joined() and online.is_quick()


func _process(_delta: float) -> void:
	if not online.is_joined() or not state.game_started or online.is_lost():
		return
	var seconds := online.seconds_left()
	hud.turn_left = -1.0 if seconds < 0.0 else seconds / TriominoOnlineRoom.TURN_SECONDS
	if _is_local_turn() and not _was_hurried and seconds >= 0.0 and seconds < HURRY_SECONDS:
		_was_hurried = true
		sounds.play("your_turn")
		_queue_game_event(tr("Hurry up!"), tr("%d seconds left") % int(HURRY_SECONDS), TriominoStyle.RED)


## This player's number: a seat online, or a network ID on the same Wi-Fi.
func _my_id() -> int:
	return online.seat_id if online.is_joined() else multiplayer.get_unique_id()


func _is_host() -> bool:
	return online.is_host() if online.is_joined() else multiplayer.is_server()


# --- What the player sees -----------------------------------------------------


func _reset_board_and_tray() -> void:
	board.reset_board()
	total_score = 0
	selected_tray_piece = null
	_was_local_turn = false
	for piece_id in tray_pieces:
		var piece: TriominoPiece = tray_pieces[piece_id]
		piece.configure(
			piece_id,
			PieceCatalogScript.typed_numbers(piece_definitions[piece_id]),
			TRAY_TILE_SIDE
		)
		piece.set_selected(false)
		piece.set_available(true)
	_show_message("", "")


func _set_game_controls_enabled(enabled: bool) -> void:
	var remaining := state.remaining_piece_ids(_my_id())
	for piece_id in tray_pieces:
		var piece: TriominoPiece = tray_pieces[piece_id]
		piece.visible = remaining.has(piece_id)
		piece.set_available(enabled and piece.visible)
	_sync_tray_order()
	_refresh_tray_playability()
	_update_draw_button()


func _sync_tray_order() -> void:
	var local_peer_id := _my_id()
	var acquired_piece_ids: Array = state.player_tray_piece_ids.get(local_peer_id, [])
	var target_index := 0
	for piece_id in acquired_piece_ids:
		if not tray_pieces.has(piece_id):
			continue
		var piece: TriominoPiece = tray_pieces[piece_id]
		hud.hand_tray.move_child(piece, target_index)
		target_index += 1


func _refresh_tray_playability() -> void:
	var local_peer_id := _my_id()
	for piece_id in tray_pieces:
		var piece: TriominoPiece = tray_pieces[piece_id]
		var should_show := (
			state.game_started
			and state.has_tray_piece(local_peer_id, piece_id)
			and not state.has_used_piece(local_peer_id, piece_id)
		)
		var is_playable := false
		if should_show:
			var base_numbers := PieceCatalogScript.typed_numbers(piece_definitions[piece_id])
			is_playable = board.can_place_numbers_anywhere(base_numbers)
		piece.set_playability_indicator(should_show, is_playable)


func _update_draw_button() -> void:
	hud.draw_button.disabled = (
		not state.game_started
		or not _is_local_turn()
		or state.well_piece_count <= 0
		or state.player_current_turn_draws >= TriominoMatchEngine.MAX_DRAWS
	)
	hud.draw_button.text = tr("Draw") + "\n" + tr("%d left") % state.well_piece_count


func _update_game_ui() -> void:
	total_score = int(state.player_scores.get(_my_id(), 0))
	_rebuild_player_cards()
	_refresh_tray_playability()
	_update_draw_button()
	var is_local_turn := state.game_started and _is_local_turn()
	if not is_local_turn:
		_deselect_piece()
	elif not _was_local_turn:
		sounds.play("your_turn")
		sounds.vibrate(40)
	_was_local_turn = is_local_turn


func _rebuild_player_cards() -> void:
	var cards: Array[Dictionary] = []
	for peer_id in state.player_order:
		cards.append({
			"id": peer_id, "name": _shown_name(peer_id), "tiles": state.remaining_piece_count(peer_id),
			"score": int(state.player_scores.get(peer_id, 0)),
			"active": state.game_started and peer_id == state.current_player_id(),
		})
	hud.show_players(cards)


func _queue_game_event(title: String, detail: String, accent: Color) -> void:
	game_event_queue.append({"title": title, "detail": detail, "accent": accent})
	if not game_event_active:
		_play_next_game_event.call_deferred()


func _play_next_game_event() -> void:
	if game_event_active or game_event_queue.is_empty() or not is_inside_tree():
		return
	game_event_active = true
	var game_event: Dictionary = game_event_queue.pop_front()
	_show_message(game_event.title, game_event.detail, game_event.accent)
	hud.status.modulate.a = 0.0
	var fade := create_tween()
	fade.tween_property(hud.status, "modulate:a", 1.0, 0.18)
	fade.tween_interval(0.95)
	await fade.finished
	game_event_active = false
	if not game_event_queue.is_empty():
		_play_next_game_event.call_deferred()
	elif state.game_started and selected_tray_piece == null:
		_show_turn_prompt()


func _show_message(title: String, detail: String, accent: Color = TriominoStyle.SUN) -> void:
	hud.show_message(title, detail, accent)


func _show_turn_prompt() -> void:
	if not _is_local_turn():
		_show_message(tr("%s is thinking…") % state.current_player_name(), "", TriominoStyle.LILAC)
		return
	for piece_id in state.remaining_piece_ids(_my_id()):
		if tray_pieces[piece_id].can_play_anywhere:
			_show_message(tr("Your turn!"), tr("Pick a bright tile."))
			return
	_show_message(tr("Your turn!"), tr("Nothing fits. Draw a tile."))


func _animate_draw(peer_id: int, piece_id: int) -> void:
	if not is_inside_tree():
		return
	var target_control: Control = hud.card_of(peer_id)
	if peer_id == _my_id() and tray_pieces.has(piece_id):
		var local_piece: TriominoPiece = tray_pieces[piece_id]
		if local_piece.visible:
			target_control = local_piece
			local_piece.pivot_offset = local_piece.size * 0.5
			local_piece.scale = Vector2(0.68, 0.68)
			local_piece.modulate.a = 0.25
			var reveal_tween := local_piece.create_tween().set_parallel(true)
			reveal_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			reveal_tween.tween_interval(0.28)
			reveal_tween.tween_property(local_piece, "scale", Vector2.ONE, 0.36).set_delay(0.28)
			reveal_tween.tween_property(local_piece, "modulate:a", 1.0, 0.2).set_delay(0.28)
	if target_control == null:
		return
	var source := hud.center_in_fx(hud.draw_button)
	var target := hud.center_in_fx(target_control)
	# A blank tile: only its new owner may see the numbers.
	var flight_token := Control.new()
	flight_token.size = Vector2(54, 54)
	flight_token.position = source - flight_token.size * 0.5
	flight_token.pivot_offset = flight_token.size * 0.5
	flight_token.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var blank_face := TriominoTileFace.new()
	blank_face.position = flight_token.size * 0.5
	blank_face.side = 58.0
	flight_token.add_child(blank_face)
	hud.fx_layer.add_child(flight_token)
	var arc_peak := source.lerp(target, 0.48) + Vector2(0, -72)
	var flight_tween := flight_token.create_tween()
	flight_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	flight_tween.tween_property(flight_token, "position", arc_peak - flight_token.size * 0.5, 0.28)
	flight_tween.parallel().tween_property(flight_token, "rotation_degrees", 150.0, 0.28)
	flight_tween.parallel().tween_property(flight_token, "scale", Vector2(1.22, 1.22), 0.28)
	flight_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	flight_tween.tween_property(flight_token, "position", target - flight_token.size * 0.5, 0.32)
	flight_tween.parallel().tween_property(flight_token, "rotation_degrees", 300.0, 0.32)
	flight_tween.parallel().tween_property(flight_token, "scale", Vector2(0.45, 0.45), 0.32)
	flight_tween.tween_callback(flight_token.queue_free)
	TriominoStyle.punch(hud.draw_button)


func _punch_card(peer_id: int) -> void:
	var card := hud.card_of(peer_id)
	if card != null:
		TriominoStyle.punch(card)


func _shown_name(peer_id: int) -> String:
	return tr("You") if peer_id == _my_id() else str(state.players.get(peer_id, "?"))


func _refresh_lobby_ui() -> void:
	var players: Array[Dictionary] = []
	var host_id: int = online.room.get("host", -1) if online.is_joined() else 1
	var code := menus.lobby_code_edit.text if multiplayer.is_server() else ""
	if online.is_joined():
		code = "" if online.is_quick() else online.code
	for peer_id in state.player_order:
		players.append({
			"name": str(state.players.get(peer_id, "?")),
			"wins": int(state.player_wins.get(peer_id, 0)),
			"host": peer_id == host_id, "connected": online.is_seat_connected(peer_id),
		})
	menus.show_table(players, _is_host(), code)


func _is_local_turn() -> bool:
	return state.is_peer_turn(_my_id())


func _clean_display_name(raw_name: String) -> String:
	return raw_name.strip_edges().replace("\n", " ").replace("\r", " ").substr(0, 24)


func _make_unique_name(requested_name: String) -> String:
	var existing_names: Array[String] = []
	for peer_id in state.players:
		existing_names.append(str(state.players[peer_id]).to_lower())
	if not existing_names.has(requested_name.to_lower()):
		return requested_name
	var suffix := 2
	while existing_names.has((requested_name + " (%d)" % suffix).to_lower()):
		suffix += 1
	return (requested_name + " (%d)" % suffix).substr(0, 24)


func _find_lan_ipv4() -> String:
	for address in IP.get_local_addresses():
		if address.contains(":") or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		return address
	return "127.0.0.1"
