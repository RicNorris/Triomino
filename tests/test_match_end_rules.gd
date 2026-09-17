extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	main.state.session_active = true
	main.state.players = {1: "Host", 2: "Guest", 3: "Leader"}
	main.state.player_wins = {1: 0, 2: 0, 3: 0}

	# A non-host empties their tray. The finisher gets the official adjustment,
	# but the player with the highest resulting score wins the match.
	var first_order: Array[int] = [2, 1, 3]
	var first_trays := {2: [0], 1: [55], 3: [1]}
	main.state.begin_round(first_order, {2: 0, 1: 100, 3: 0}, first_trays, 10)
	var first_well: Array[int] = [2, 3, 4]
	main.dealer.piece_well = first_well
	var guest_numbers: Array[int] = main.PieceCatalogScript.typed_numbers(main.piece_definitions[0])
	main._process_play_request(2, 0, guest_numbers, Vector2.ZERO, 0.0)
	var first_values: Dictionary = {
		2: 0,
		1: main.scoring.tile_value(main.PieceCatalogScript.typed_numbers(main.piece_definitions[55])),
		3: main.scoring.tile_value(main.PieceCatalogScript.typed_numbers(main.piece_definitions[1])),
	}
	var finishing_adjustment: int = main.scoring.finishing_adjustment(2, first_values)
	_expect(not main.state.game_started, "A guest emptying their tray should end the match on the host.")
	_expect(main.state.player_scores[2] == finishing_adjustment, "The finisher should receive 25 plus all opponent tray values.")
	_expect(main.state.player_scores[1] == 100, "Other scores should remain unchanged when a player finishes.")
	_expect(main.state.player_wins[1] == 1, "The highest final score, not necessarily the finisher, should win the match.")
	_expect(main.state.player_wins[2] == 0, "Finishing first must not automatically count as the match win.")
	_expect("FINAL LEADERBOARD" in main.win_summary_label.text, "The match result should include a leaderboard.")

	# An empty well does not freeze a match: an individually blocked player is
	# skipped for free when the next player still has a legal move.
	main.board.placed_pieces.clear()
	main.board.placed_pieces.append({
		"center": Vector2(300.0, 300.0),
		"rotation": 0.0,
		"numbers": [0, 0, 0],
	})
	var empty_well_order: Array[int] = [1, 2]
	main.state.begin_round(empty_well_order, {1: 7, 2: 9}, {1: [55], 2: [0]}, 0)
	main.dealer.piece_well.clear()
	main._resolve_empty_well_turns()
	_expect(main.state.game_started, "The match should continue when another player can still move.")
	_expect(main.state.current_player_id() == 2, "An unplayable empty-well turn should pass automatically.")
	_expect(main.state.player_scores == {1: 7, 2: 9}, "An empty-well pass should have no penalty.")

	# With an empty well and no legal tile for anyone, the lowest tray value wins
	# the blocked match and receives opponents' values minus their own.
	main.board.placed_pieces.clear()
	main.board.placed_pieces.append({
		"center": Vector2(300.0, 300.0),
		"rotation": 0.0,
		"numbers": [6, 6, 6],
	})
	var blocked_order: Array[int] = [1, 2, 3]
	var blocked_trays := {1: [0], 2: [1], 3: [55]}
	main.state.begin_round(blocked_order, {1: 0, 2: 0, 3: 0}, blocked_trays, 0)
	main.dealer.piece_well.clear()
	var blocked_values: Dictionary = main._remaining_tray_values()
	var blocked_adjustment: int = main.scoring.blocked_round_adjustment(1, blocked_values)
	main._resolve_empty_well_turns()
	_expect(not main.state.game_started, "An empty well with every player blocked should end the match.")
	_expect(main.state.player_scores[1] == blocked_adjustment, "The blocked winner should receive opponents' values minus their own.")
	_expect(main.state.player_scores[2] == 0 and main.state.player_scores[3] == 0, "Blocked-match losers should not lose points.")
	_expect(main.state.player_wins[1] == 2, "The highest settled blocked-match score should receive another match win.")
	_expect("Blocked match" in main.win_summary_label.text, "The leaderboard should explain blocked-match scoring.")

	main.queue_free()
	if failures.is_empty():
		print("Match end rule tests passed.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
