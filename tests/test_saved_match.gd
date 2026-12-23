extends SceneTree

## Closing the app in the middle of a match against the computer must lose nothing.

const MainScene := preload("res://scenes/main.tscn")
const PATH := "user://test_match.dat"

var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_every_position()
	_check_damaged_data()
	await _check_on_screen()
	DirAccess.remove_absolute(PATH)
	if _failures == 0:
		print("Saved match tests passed.")
		quit()
	else:
		quit(1)


## Saves and reloads after every action of whole matches, and plays on with the
## reloaded copy.
func _check_every_position() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var saved := TriominoSavedMatch.new()
	_expect(saved.path.is_empty(), "Tests must not touch the player's own match")
	saved.path = PATH
	for player_count in [2, 3, 4]:
		var ids: Array[int] = []
		ids.assign(range(1, player_count + 1))
		var engine := TriominoMatchEngine.new()
		engine.dealer.rng_seed = player_count
		engine.start_match(ids, 200)
		while engine.is_match_active():
			saved.store(engine, 1)
			var copy := TriominoMatchEngine.new()
			copy.dealer.rng_seed = player_count
			if saved.restore(copy) != 1 or copy.save_data() != engine.save_data():
				_expect(false, "A saved position should load unchanged")
				return
			engine = copy
			if engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
				engine.start_next_round()
				continue
			var player_id := engine.current_player()
			var action := TriominoBotPlayer.choose_action(engine.view_for(player_id), 0, rng)
			var result := (
				engine.play(player_id, action.piece_id, action.numbers, action.cell)
				if action.type == "play" else engine.draw(player_id)
			)
			_expect(result.ok, "The reloaded match should accept a normal move")
	saved.clear()
	_expect(not saved.exists(), "A cleared match should be gone")


func _check_damaged_data() -> void:
	var engine := TriominoMatchEngine.new()
	engine.dealer.rng_seed = 3
	engine.start_match([1, 2], 0)
	var player_id := engine.current_player()
	var piece_id: int = engine.hands[player_id][0]
	engine.play(player_id, piece_id, engine.numbers_of(piece_id), TriominoGrid.ORIGIN)
	var good := engine.save_data()
	_expect(TriominoMatchEngine.new().load_data(good), "Good data should load")
	for key in good:
		for wrong in [null, "x", -7, [], [1, 1], [[1, 2]], {}, {1: "x", 2: null}]:
			# Any whole number is a possible target.
			if key == "target" and wrong is int:
				continue
			var bad := good.duplicate(true)
			bad[key] = wrong
			var victim := TriominoMatchEngine.new()
			_expect(not victim.load_data(bad), "Damaged %s should be refused: %s" % [key, wrong])
			_expect(not victim.is_match_active(), "A refused match should not run")
	var duplicated := good.duplicate(true)
	duplicated.well[0] = duplicated.well[1]
	_expect(not engine.load_data(duplicated), "A tile in two places should be refused")

	var saved := TriominoSavedMatch.new()
	saved.path = PATH
	for bytes in [PackedByteArray(), PackedByteArray([1, 2, 3]), var_to_bytes("text"), var_to_bytes({"version": 99})]:
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		file.store_buffer(bytes)
		file.close()
		_expect(not saved.exists(), "An unreadable file should be ignored")


func _check_on_screen() -> void:
	_remove_file()
	var main: Variant = _open_game()
	await process_frame
	_expect(not main.menus.resume_button.visible, "Nothing to continue at first")
	main.settings.opponents = 1
	main.settings.level = 2
	main.engine.dealer.rng_seed = 0
	main._start_solo_match()
	while main.engine.grid.tiles.size() < 6:
		main.bot_levels.merge({1: 0})
		main._play_bot_turn()
	main.bot_levels.erase(1)
	main._save_solo_match()
	var before: Dictionary = main.engine.save_data()
	_expect(main.menus.leave_note.text.begins_with("It's saved"), "Leaving should say the match is saved")
	main.free()

	main = _open_game()
	await process_frame
	_expect(main.menus.resume_button.visible, "The match should be offered after a restart")
	main.menus.resume_button.pressed.emit()
	_expect(main.engine.save_data() == before, "The same match should continue")
	_expect(not main.menus.visible, "The board should be on screen")
	_expect(main.board.placed_pieces.size() == before.placed.size(), "Every placed tile should be back")
	_expect(main.board.grid.tiles == main.engine.grid.tiles, "Tiles should be where they were")
	_expect(main.state.player_scores == before.scores, "Scores should be back")
	_expect(main.state.current_player_id() == main.engine.current_player(), "The turn should be the same")
	_expect(main.state.player_current_turn_draws == before.draws, "Draws this turn should be remembered")
	_expect(main.hud.hand_tray.visible_tiles().size() == before.hands[1].size(), "The hand should be back")
	_expect(main.bot_levels == {2: 2, 3: 2}, "The opponents should keep their level")

	main._leave_lobby()
	_expect(main.menus.resume_button.visible, "Leaving should keep the match")
	main._resume_solo_match()
	main.bot_levels.merge({1: 0})
	while main.engine.is_match_active():
		main._play_bot_turn()
	_expect(not FileAccess.file_exists(PATH), "A finished match should be forgotten")
	_expect(not main.menus.resume_button.visible, "A finished match should not be offered")

	# Closed while the results of a round were on screen.
	main._leave_lobby()
	main.settings.match_length = 1
	main._start_solo_match()
	main.bot_levels.merge({1: 0})
	while main.engine.phase == TriominoMatchEngine.Phase.PLAYING:
		main._play_bot_turn()
	var scores: Dictionary = main.engine.scores.duplicate()
	main._leave_lobby()
	main._resume_solo_match()
	_expect(main.engine.round_number == 2, "The next round should start")
	_expect(main.state.player_scores == scores, "Scores should carry over")
	main._leave_lobby()
	main.free()


func _remove_file() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)


func _open_game() -> Variant:
	var main: Variant = MainScene.instantiate()
	main.saved_match.path = PATH
	root.add_child(main)
	return main


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
