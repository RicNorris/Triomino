extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	main.menus.close()
	for shape in [Vector2(1280, 800), Vector2(412, 915), Vector2(915, 412)]:
		main.safe_area.set_anchors_preset(Control.PRESET_TOP_LEFT)
		# Twice, because the first change may still be held back by the old layout.
		for attempt in 2:
			main.safe_area.size = shape
			await process_frame
			await process_frame
		var hud: TriominoGameHud = main.hud
		_expect(hud.size.is_equal_approx(shape), "The screen should fit in %s, not need %s" % [shape, hud.size])
		_expect(hud.board.size.y > shape.y * 0.45, "The board should get most of a %s screen" % shape)
		for control in [hud.hand_tray, hud.player_cards, hud.status, hud.draw_button, hud.menu_button]:
			_expect(
				not hud.board.get_global_rect().intersects(control.get_global_rect()),
				"Nothing should cover the board on a %s screen" % shape
			)

	# A finger leaves a selected tile, and then the match ends.
	var piece := TriominoPiece.new()
	main.hud.add_tile(piece)
	piece.set_selected(true)
	piece.mouse_exited.emit()
	piece.set_selected(false)
	_expect(piece.z_index == 0, "A tile no longer selected should not stay above the others")
	piece.mouse_entered.emit()
	_expect(main.menus.z_index > piece.z_index, "No tile should be drawn above the menus")
	piece.free()
	main._open_tutorial()
	_expect(main.tutorial.z_index >= main.menus.z_index, "The menus should not cover the tutorial")
	main._close_tutorial()

	main.state.session_active = true
	main.state.players = {1: "Ricardo"}
	var order: Array[int] = [1]
	main.state.player_order = order
	main.state.player_wins = {1: 1}
	main._apply_match_ended({
		"round_winner_id": 1,
		"match_winner_ids": [1],
		"end_reason": "empty_tray",
		"scores": {1: 42},
		"wins": {1: 2},
		"remaining_values": {1: 0},
		"score_adjustments": {1: 25},
	})
	_expect(main.menus.current() == "results", "A win should open the results")
	_expect(main.menus.winner_name_label.text == "You win!", "The results should name the winner")
	_expect(main.menus.results_rows.find_child("Score", true, false).text == "42", "The results should show the score")
	_expect(main.state.player_wins[1] == 2, "The synchronized match win should be retained")

	main._continue_after_results()
	_expect(main.menus.current() == "table", "Continue should return to the table")
	main.queue_free()

	if _failures == 0:
		print("Screen layout and results tests passed.")
		quit()
	else:
		printerr("%d winner UI test(s) failed." % _failures)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
