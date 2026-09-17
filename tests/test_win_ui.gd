extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	_expect(main.theme != null, "The main scene should use the light theme")
	_expect(main.board.BOARD_COLOR.get_luminance() > 0.75, "The board should use a light background")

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
	_expect(main.win_overlay.visible, "A win should open the winner window")
	_expect(not main.lobby_overlay.visible, "The lobby should stay hidden behind the winner window")
	_expect(main.winner_name_label.text == "RICARDO WINS!", "The winner window should show the display name")
	_expect("FINAL LEADERBOARD" in main.win_summary_label.text, "The winner window should show the final leaderboard")
	_expect("42 points" in main.win_summary_label.text, "The leaderboard should show the final score")
	_expect(main.state.player_wins[1] == 2, "The synchronized match win should be retained")

	main._continue_after_win()
	_expect(not main.win_overlay.visible, "Continue should close the winner window")
	_expect(main.lobby_overlay.visible, "Continue should reveal the lobby")
	main.queue_free()

	if _failures == 0:
		print("Winner window and light theme tests passed.")
		quit()
	else:
		printerr("%d winner UI test(s) failed." % _failures)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
