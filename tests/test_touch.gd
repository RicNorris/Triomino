extends SceneTree

## Sends real touch and mouse events through the window.

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0
var _main: Variant


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(412, 915)
	_main = MainScene.instantiate()
	root.add_child(_main)
	await process_frame
	_main.engine.dealer.rng_seed = 0
	_main.bot_rng.seed = 1
	_main._start_solo_match()
	# Seat the player first, so the test never waits for the computer.
	while _main.engine.current_player() != 1:
		_main._leave_lobby()
		_main.engine.dealer.rng_seed += 1
		_main._start_solo_match()
	for frame in 5:
		await process_frame
	var board: TriominoBoard = _main.board

	# Drag a tile from the hand to the middle of the board.
	var tile: TriominoPiece = _main.hud.hand_tray.visible_tiles()[0]
	var from := tile.get_global_rect().get_center()
	var to := board.get_global_rect().get_center()
	_mouse_button(from, true)
	_expect(_main.selected_tray_piece == tile, "Touching a tile should select it")
	for step in range(1, 9):
		_mouse_move(from.lerp(to, step / 8.0), from.lerp(to, (step - 1) / 8.0))
	_expect(board.placed_pieces.is_empty(), "Dragging should not place the tile before it is let go")
	_mouse_button(to, false)
	_expect(board.placed_pieces.size() == 1, "Letting go over the board should place the tile")
	_expect(board.placed_pieces[0].piece_id == tile.piece_id, "The dragged tile should be the one placed")
	_expect(tile.modulate.a == 1.0, "A dragged tile should not stay faded")

	# One finger moves the view, and does not count as a tap.
	var offset := board._view_offset
	_mouse_button(to, true)
	_mouse_move(to + Vector2(60, 20), to)
	_mouse_button(to + Vector2(60, 20), false)
	_expect(board._view_offset.is_equal_approx(offset + Vector2(60, 20)), "One finger should move the board")
	_expect(_main.hud.fit_button.visible, "Moving the board should offer Fit")

	# Two fingers zoom around the point between them.
	var middle := board.size * 0.5
	var under_middle := board._screen_to_world(middle)
	var zoom := board._view_zoom
	_finger(0, to - Vector2(50, 0), true)
	_finger(1, to + Vector2(50, 0), true)
	_finger_move(0, to - Vector2(60, 0))
	_finger_move(1, to + Vector2(60, 0))
	_expect(is_equal_approx(board._view_zoom, zoom * 1.2), "Spreading two fingers should zoom in by the same amount")
	_expect(board._screen_to_world(middle).distance_to(under_middle) < 0.5, "The board should stay under the fingers")
	_finger(0, to, false)
	_finger(1, to, false)
	_expect(board._touches.is_empty(), "Lifted fingers should be forgotten")
	_main.hud.fit_button.pressed.emit()
	_expect(not _main.hud.fit_button.visible, "Fit should go away once used")

	# Android reports each press of Back twice, sometimes a frame apart.
	await _press_back()
	_expect(_main.menus.current() == "pause", "Back should pause the match")
	await create_timer(0.3).timeout
	await _press_back()
	_expect(_main.menus.current() == "", "Back should close the pause menu")

	_main._leave_lobby()
	_main.queue_free()
	if _failures == 0:
		print("Touch tests passed.")
		quit()
	else:
		quit(1)


func _press_back() -> void:
	for report in 2:
		_main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await process_frame


func _mouse_button(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.pressed = pressed
	event.position = at
	root.push_input(event, true)


func _mouse_move(at: Vector2, before: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = at
	event.relative = at - before
	root.push_input(event, true)


func _finger(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)


func _finger_move(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
