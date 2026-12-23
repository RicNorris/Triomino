extends SceneTree

## Plays the whole tutorial through its real controls.

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	main._open_tutorial()
	await process_frame
	var tutorial: TriominoTutorial = main.tutorial
	var definitions := TriominoPieceCatalog.generate_complete_set()
	var expected_bonus := {3: 40, 4: 50, 5: 25 + 14}
	for index in TriominoTutorial.STEPS.size():
		var step := TriominoTutorial.STEPS[index]
		var label := "step %d" % (index + 1)
		_expect(tutorial.step_index == index, "%s should be on screen" % label)
		var ids: Array = step.hand.duplicate()
		if step.has("drawn"):
			ids.append(step.drawn)
		for cell in step.tiles:
			var numbers := TriominoPieceCatalog.typed_numbers(step.tiles[cell])
			var id := -1
			for candidate in definitions.size():
				if TriominoPieceCatalog.is_valid_rotation(definitions[candidate], numbers):
					id = candidate
			_expect(id >= 0, "%s uses a tile that does not exist: %s" % [label, numbers])
			_expect(not ids.has(id), "%s uses tile %s twice" % [label, numbers])
			ids.append(id)
		_expect(_table_is_legal(step.tiles), "%s starts from an impossible table" % label)

		if step.has("drawn"):
			for piece in tutorial.hud.hand_tray.visible_tiles():
				_expect(not piece.can_play_anywhere, "%s should start with nothing to play" % label)
			tutorial.hud.draw_button.pressed.emit()
		var before := tutorial.score
		for piece in tutorial.hud.hand_tray.visible_tiles():
			_expect(piece.can_play_anywhere == (piece.piece_id == step.answer), "%s should have one playable tile" % label)
			if piece.piece_id == step.answer:
				_click(piece, piece.size * 0.5)
		var board := tutorial.hud.board
		_click(board, board._world_to_screen(board._cell_center(step.cell)))
		_expect(board.placed_pieces.size() == step.tiles.size() + 1, "%s: tapping the spot should place the tile" % label)
		var tile_points := 0
		for number in definitions[step.answer]:
			tile_points += number
		var expected: int = tile_points + expected_bonus.get(index, 0) - (5 if step.has("drawn") else 0)
		_expect(tutorial.score - before == expected, "%s should score %d, not %d" % [label, expected, tutorial.score - before])
		tutorial.hud.draw_button.pressed.emit()
	await process_frame
	_expect(main.tutorial == null and main.menus.current() == "solo", "Finishing should offer a first match")
	_expect(main.settings.tutorial_done, "Finishing should be remembered")
	main.queue_free()
	if _failures == 0:
		print("Tutorial tests passed.")
		quit()
	else:
		quit(1)


## True when the tiles can be laid in the listed order.
func _table_is_legal(tiles: Dictionary) -> bool:
	var grid := TriominoGrid.new()
	for cell in tiles:
		var numbers := TriominoPieceCatalog.typed_numbers(tiles[cell])
		if not grid.is_legal(cell, numbers):
			return false
		grid.place(cell, numbers)
	return true


func _click(control: Control, at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		control._gui_input(event)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
