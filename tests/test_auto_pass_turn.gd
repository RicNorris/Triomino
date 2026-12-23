extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	# The penalties themselves are covered by test_match_engine.gd. This checks
	# that the referee's automatic pass reaches the screen.
	main.state.session_active = true
	main.state.players = {1: "Player 1", 2: "Player 2"}
	var player_order: Array[int] = [1, 2]
	main.state.player_order = player_order
	main._begin_match()
	main.engine.order = player_order.duplicate()
	main.state.player_order = player_order.duplicate()
	var hand: Array[int] = [0]
	main.engine.hands[1] = hand
	main.state.player_tray_piece_ids[1] = hand.duplicate()
	var blocked_draws: Array[int] = [1, 2, 3, 4]
	main.engine.dealer.piece_well = blocked_draws
	var unmatched: Array[int] = [6, 6, 6]
	main.engine.grid.place(TriominoGrid.ORIGIN, unmatched)

	main._process_draw_from_well_requested(1)
	main._process_draw_from_well_requested(1)
	_expect(main.state.current_player_id() == 1, "The turn should remain active through the second draw.")
	main._process_draw_from_well_requested(1)
	_expect(main.state.current_player_id() == 2, "The third failed draw should pass the turn on screen.")
	_expect(main.state.player_current_turn_draws == 0, "The pass should reset the draw count.")
	_expect(main.state.player_tray_piece_ids[1].size() == 4, "All three drawn pieces should reach the tray.")
	_expect(main.state.player_scores[1] == -25, "The screen should show the 25-point penalty.")
	_expect(not _has_pass_turn_button(main), "The manual pass-turn button should be removed.")

	if failures.is_empty():
		print("Automatic pass turn tests passed.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _has_pass_turn_button(node: Node) -> bool:
	if node is Button and "pass turn" in node.text.to_lower():
		return true
	for child in node.get_children():
		if _has_pass_turn_button(child):
			return true
	return false


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
