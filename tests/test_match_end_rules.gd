extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	# The scoring rules are covered by test_match_engine.gd. This checks what the
	# players see when rounds and matches end.
	main.state.session_active = true
	main.state.players = {1: "Host", 2: "Guest"}
	main.state.player_wins = {1: 0, 2: 0}
	var order: Array[int] = [2, 1]
	main.state.player_order = order
	main.settings.match_length = 1
	main._begin_match()
	_expect(main.engine.target_score == 400, "The match length option should choose a 400-point match.")

	_leave_one_tile(main, 2, 1, {1: 100, 2: 0})
	_expect(main.menus.current() == "results", "The end of a round should open the result window.")
	_expect(main.menus.winner_name_label.text == "Round 1 is over", "A round result should not look like a final result.")
	_expect(main.state.player_wins == {1: 0, 2: 0}, "A round should not count as a match win.")
	_expect(not main.menus.continue_button.disabled, "The host should be able to start the next round.")
	_expect(main.total_score == main.state.player_scores[1], "The score shown should include the end-of-round points.")
	var carried_scores: Dictionary = main.state.player_scores.duplicate()
	main._continue_after_results()
	_expect(main.state.game_started and not main.menus.visible, "The next round should start.")
	_expect(main.state.player_scores == carried_scores, "Scores should carry over on screen.")
	_expect(main.board.placed_pieces.is_empty(), "The next round should start on an empty board.")

	_leave_one_tile(main, 2, 1, {1: 450, 2: 0})
	_expect(main.menus.winner_name_label.text == "You win!", "The last round should name the match winner.")
	_expect(main.state.player_wins == {1: 1, 2: 0}, "The highest score, not the finisher, should win the match.")

	main._begin_match()
	main._on_peer_disconnected(2)
	_expect(not main.state.game_started, "A two-player match should end when the opponent leaves.")
	_expect(main.menus.winner_name_label.text == "You win!", "The player who stayed should win.")

	main.queue_free()
	if failures.is_empty():
		print("Match end rule tests passed.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


## Puts one player a single tile away from going out, then plays that tile.
func _leave_one_tile(main: Variant, finisher: int, other: int, scores: Dictionary) -> void:
	var order: Array[int] = [finisher, other]
	var finisher_hand: Array[int] = [0]
	var other_hand: Array[int] = [1]
	main.engine.order = order
	main.engine.scores = scores
	main.engine.hands = {finisher: finisher_hand, other: other_hand}
	main.state.player_order = order.duplicate()
	main.state.player_tray_piece_ids = {finisher: [0], other: [1]}
	main._process_play_request(finisher, 0, main.engine.numbers_of(0), TriominoGrid.ORIGIN)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
