extends SceneTree

var _failures := 0


func _init() -> void:
	_run()


func _run() -> void:
	var scoring := TriominoScoring.new()
	var numbers: Array[int] = [1, 2, 3]
	_expect(scoring.draw_penalty(0) == 0, "No draw should have no penalty")
	_expect(scoring.draw_penalty(1) == 5, "The first draw should cost 5 points")
	_expect(scoring.draw_penalty(2) == 10, "The second draw should bring the penalty to 10 points")
	_expect(scoring.draw_penalty(3) == 15, "A successful play after three draws should cost 15 points")
	_expect(scoring.draw_penalty(3, true) == 25, "Three unsuccessful draws should cost 25 points")
	var third_draw_play: Dictionary = scoring.placement_score(numbers, {}, 3)
	_expect(third_draw_play.total == -9, "Playing the 1-2-3 after a third draw should score 6 minus 15")

	var finishing_values := {1: 0, 2: 6, 3: 9}
	_expect(
		scoring.finishing_adjustment(1, finishing_values) == 40,
		"Finishing should award 25 plus every opponent's remaining tile value"
	)
	_expect(
		scoring.blocked_adjustments({1: 8, 2: 4, 3: 11}) == {1: -8, 2: -4, 3: -11},
		"In a blocked match every player should lose their own remaining tiles"
	)
	var bridge_score := scoring.placement_score(numbers, {"hexagons": 0, "bridge": true})
	_expect(bridge_score.total == 46, "A bridge should add 40 to the tile value")
	# Finding bridges and hexagons on the board is covered by test_match_engine.gd.

	if _failures == 0:
		print("Bridge and hexagon scoring tests passed.")
		quit()
	else:
		printerr("%d scoring pattern test(s) failed." % _failures)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
