extends SceneTree

const UP := TriominoGrid.UP
const DOWN := TriominoGrid.DOWN
const CENTER := Vector3i.ZERO

var _failures := 0


func _init() -> void:
	_test_grid_geometry()
	_test_bridges_and_hexagons()
	_test_turn_order_and_refusals()
	_test_drawing()
	_test_going_out()
	_test_blocked_round()
	_test_free_skip_on_empty_well()
	_test_classic_match()
	_test_leavers()
	_test_hidden_information()
	if _failures == 0:
		print("Match engine tests passed.")
		quit()
	else:
		printerr("%d match engine test(s) failed." % _failures)
		quit(1)


func _test_grid_geometry() -> void:
	for cell in [Vector3i(2, -3, UP), Vector3i(-1, 4, DOWN)]:
		var corners := TriominoGrid.corners_of(cell)
		var neighbors := TriominoGrid.neighbors_of(cell)
		for index in 3:
			var shared := TriominoGrid.corners_of(neighbors[index])
			_expect(
				shared.has(corners[index]) and shared.has(corners[(index + 1) % 3]),
				"Neighbour %d of %s should share edge %d" % [index, cell, index]
			)
			_expect(TriominoGrid.neighbors_of(neighbors[index]).has(cell), "Neighbours should be mutual")
		# The drawn triangle must agree with the lattice, or tiles would show
		# numbers at the wrong corners.
		var drawn := TriominoPiece.get_triangle_vertices(
			TriominoGrid.center_of(cell, 100.0), 100.0, TriominoGrid.rotation_degrees_of(cell)
		)
		for index in 3:
			var neighbor_cell := neighbors[index]
			var neighbor_drawn := TriominoPiece.get_triangle_vertices(
				TriominoGrid.center_of(neighbor_cell, 100.0), 100.0, TriominoGrid.rotation_degrees_of(neighbor_cell)
			)
			for corner_index in [index, (index + 1) % 3]:
				var other_index := TriominoGrid.corners_of(neighbor_cell).find(corners[corner_index])
				_expect(
					drawn[corner_index].distance_to(neighbor_drawn[other_index]) < 0.01,
					"Drawn corners should coincide where the lattice says they touch"
				)


func _test_bridges_and_hexagons() -> void:
	# Cells around CENTER's corners, in ring order.
	var grid := TriominoGrid.new()
	var corners := TriominoGrid.corners_of(CENTER)
	grid.place(TriominoGrid.neighbors_of(CENTER)[0], [0, 0, 0])
	_expect(not grid.features_at(CENTER).bridge, "One matched side alone is not a bridge")
	# A tile touching only the corner opposite edge 0.
	grid.place(_cell_touching_only(corners[2]), [0, 0, 0])
	_expect(grid.features_at(CENTER).bridge, "One side plus the opposite corner is a bridge")
	grid.place(TriominoGrid.neighbors_of(CENTER)[1], [0, 0, 0])
	_expect(not grid.features_at(CENTER).bridge, "A tile with two matched sides is not a bridge")

	for expected in [1, 2, 3]:
		grid = TriominoGrid.new()
		for corner_index in expected:
			for cell in _cells_around(corners[corner_index]):
				if cell != CENTER and not grid.tiles.has(cell):
					grid.place(cell, [0, 0, 0])
		var features := grid.features_at(CENTER)
		_expect(features.hexagons == expected, "%d hexagon(s) should be found" % expected)
		var score := TriominoScoring.new().placement_score([1, 2, 3], features)
		_expect(score.total == 6 + [50, 60, 70][expected - 1], "Hexagon bonuses should be 50, 60 and 70")


func _test_turn_order_and_refusals() -> void:
	var engine := _engine([1, 2], {1: [[0, 0, 0], [5, 5, 5]], 2: [[0, 1, 2], [3, 3, 3]]}, [[4, 4, 4]])
	_expect(not engine.play(2, _id([0, 1, 2]), [0, 2, 1], CENTER).ok, "Out-of-turn plays should be refused")
	_expect(not engine.play(1, _id([4, 4, 4]), [4, 4, 4], CENTER).ok, "Tiles outside the hand should be refused")
	_expect(not engine.play(1, _id([0, 0, 0]), [0, 0, 1], CENTER).ok, "Altered numbers should be refused")
	_expect(not engine.play(1, _id([0, 0, 0]), [0, 0, 0], Vector3i(5, 5, UP)).ok, "The first tile goes in the centre")
	_expect(engine.scores == {1: 0, 2: 0} and engine.current_player() == 1, "Refusals should change nothing")
	_expect(engine.play(1, _id([5, 5, 5]), [5, 5, 5], CENTER).ok, "A legal first tile should be accepted")
	_expect(engine.scores[1] == 15, "A tile scores the sum of its numbers, with no starting bonus")
	_expect(engine.current_player() == 2, "The turn should advance")
	var neighbor := TriominoGrid.neighbors_of(CENTER)[0]
	_expect(not engine.play(2, _id([0, 1, 2]), [0, 2, 1], neighbor).ok, "Mismatched sides should be refused")
	_expect(not engine.play(2, _id([3, 3, 3]), [3, 3, 3], CENTER).ok, "Occupied cells should be refused")


func _test_drawing() -> void:
	var engine := _engine([1, 2], {1: [[1, 1, 1]], 2: [[2, 2, 2]]}, [[1, 1, 2], [1, 1, 3], [1, 1, 4], [0, 0, 0]])
	engine.grid.place(CENTER, [5, 5, 5])
	engine.draw(1)
	engine.draw(1)
	_expect(engine.scores[1] == 0 and engine.current_player() == 1, "The turn continues after two failed draws")
	engine.draw(1)
	_expect(engine.scores[1] == -25, "Three failed draws should cost 25 points")
	_expect(engine.current_player() == 2 and engine.draws_this_turn == 0, "Three failed draws should end the turn")

	engine = _engine([1, 2], {1: [[1, 1, 1], [5, 5, 4]], 2: [[2, 2, 2]]}, [[1, 1, 2], [1, 1, 3], [1, 1, 4], [0, 0, 0]])
	engine.grid.place(CENTER, [5, 5, 5])
	for count in 3:
		_expect(engine.draw(1).ok, "A player may draw even when able to play")
	_expect(engine.current_player() == 1, "A player with a playable tile keeps the turn after three draws")
	_expect(not engine.draw(1).ok, "A fourth draw should be refused")
	var move := TriominoBotPlayer.legal_moves(engine.view_for(1))[0]
	engine.play(1, move.piece_id, move.numbers, move.cell)
	_expect(engine.scores[1] == 14 - 15, "Three draws should cost 15 when a tile is then played")

	engine = _engine([1, 2], {1: [[1, 1, 1]], 2: [[5, 5, 4]]}, [[1, 1, 2]])
	engine.grid.place(CENTER, [5, 5, 5])
	engine.draw(1)
	_expect(engine.scores[1] == -5, "Emptying the well without a match should cost only the tiles drawn")
	_expect(engine.current_player() == 2, "Emptying the well without a match should end the turn")


func _test_going_out() -> void:
	var engine := _engine([1, 2, 3], {1: [[1, 2, 3]], 2: [[5, 5, 5]], 3: [[0, 0, 1]]}, [[4, 4, 4]])
	engine.scores = {1: 0, 2: 100, 3: 0}
	var result := engine.play(1, _id([1, 2, 3]), [1, 3, 2], CENTER)
	var ended: Dictionary = result.events[-1]
	_expect(engine.scores == {1: 6 + 25 + 16, 2: 100, 3: 0}, "Going out earns 25 plus all opponents' tiles")
	_expect(ended.end_reason == "empty_tray" and ended.match_over, "A quick match should end after one round")
	_expect(ended.match_winner_ids == [2], "The highest score wins, not whoever goes out")
	_expect(not engine.play(2, _id([5, 5, 5]), [5, 5, 5], CENTER).ok, "No moves are accepted after the end")


func _test_blocked_round() -> void:
	var engine := _engine([1, 2, 3], {1: [[5, 5, 5], [1, 1, 1]], 2: [[1, 1, 2]], 3: [[2, 2, 2]]}, [])
	engine.scores = {1: 0, 2: 10, 3: 10}
	var result := engine.play(1, _id([5, 5, 5]), [5, 5, 5], CENTER)
	var ended: Dictionary = result.events[-1]
	_expect(ended.end_reason == "blocked", "Nobody able to move with an empty well should end the round")
	_expect(engine.scores == {1: 12, 2: 6, 3: 4}, "Every player should lose their own remaining tiles")


func _test_free_skip_on_empty_well() -> void:
	var engine := _engine([1, 2, 3], {1: [[5, 5, 5], [5, 5, 4]], 2: [[1, 1, 2]], 3: [[2, 2, 2]]}, [])
	var result := engine.play(1, _id([5, 5, 5]), [5, 5, 5], CENTER)
	_expect(result.events.size() == 3, "Both blocked players should be skipped")
	_expect(engine.current_player() == 1, "The only player who can move should be next")
	_expect(engine.scores == {1: 15, 2: 0, 3: 0}, "Skips on an empty well should be free")


func _test_classic_match() -> void:
	var engine := _engine([1, 2], {1: [[1, 2, 3]], 2: [[5, 5, 5]]}, [[4, 4, 4]])
	engine.target_score = 400
	engine.scores = {1: 300, 2: 380}
	var ended: Dictionary = engine.play(1, _id([1, 2, 3]), [1, 3, 2], CENTER).events[-1]
	_expect(not ended.match_over and ended.match_winner_ids.is_empty(), "Below 400 the match should go on")
	_expect(engine.is_match_active(), "Between rounds the match is still active")
	var started: Dictionary = engine.start_next_round().events[0]
	_expect(started.round == 2 and started.scores == {1: 346, 2: 380}, "Scores should carry into the next round")
	_expect(engine.hands[1].size() == 9 and engine.grid.is_empty(), "A new round should be dealt on an empty board")

	engine = _engine([1, 2], {1: [[1, 2, 3]], 2: [[5, 5, 5]]}, [[4, 4, 4]])
	engine.target_score = 400
	engine.scores = {1: 380, 2: 450}
	ended = engine.play(1, _id([1, 2, 3]), [1, 3, 2], CENTER).events[-1]
	_expect(ended.match_over and ended.match_winner_ids == [2], "Past 400 the highest score wins after the round")
	_expect(not engine.start_next_round().ok, "No round should follow the end of the match")


func _test_leavers() -> void:
	var hands := {1: [[1, 1, 1]], 2: [[2, 2, 2]], 3: [[3, 3, 3]], 4: [[4, 4, 4], [0, 0, 0]]}
	var engine := _engine([4, 1, 2, 3], hands, [[5, 5, 5]])
	engine.turn_index = 2
	engine.remove_player(4)
	_expect(engine.current_player() == 2, "An earlier player leaving should not change whose turn it is")
	_expect(engine.well_count() == 3, "A leaver's tiles should return to the well")
	engine.draws_this_turn = 2
	engine.remove_player(2)
	_expect(engine.current_player() == 3 and engine.draws_this_turn == 0, "The next player should take over a leaver's turn")
	engine.remove_player(3)
	_expect(engine.phase == TriominoMatchEngine.Phase.MATCH_OVER, "The match should end with one player left")

	engine = _engine([1, 2], {1: [[1, 1, 1]], 2: [[2, 2, 2]]}, [[5, 5, 5]])
	engine.scores = {1: 3, 2: 90}
	var ended: Dictionary = engine.remove_player(2).events[-1]
	_expect(ended.end_reason == "opponents_left" and ended.match_winner_ids == [1], "The last player left should win")


func _test_hidden_information() -> void:
	var engine := _engine([1, 2], {1: [[1, 1, 1]], 2: [[2, 2, 2]]}, [[5, 5, 5], [0, 0, 0]])
	var view := engine.view_for(1)
	_expect(not view.has("hands"), "A view should not contain other hands")
	var expected: Array[int] = [_id([0, 0, 0]), _id([2, 2, 2]), _id([5, 5, 5])]
	expected.sort()
	_expect(view.unseen_piece_ids == expected, "Unseen tiles should be listed without saying who has them")
	var copied_grid: TriominoGrid = view.grid
	copied_grid.place(CENTER, [1, 1, 1])
	_expect(engine.grid.is_empty(), "Changing a view should not change the match")


func _engine(order: Array[int], hands: Dictionary, well: Array) -> TriominoMatchEngine:
	var engine := TriominoMatchEngine.new()
	engine.start_match(order)
	engine.order = order.duplicate()
	engine.turn_index = 0
	for player_id in hands:
		engine.hands[player_id] = _ids(hands[player_id])
	engine.dealer.piece_well = _ids(well)
	return engine


func _ids(tiles: Array) -> Array[int]:
	var ids: Array[int] = []
	for tile in tiles:
		ids.append(_id(tile))
	return ids


func _id(tile: Array) -> int:
	var wanted := tile.duplicate()
	wanted.sort()
	var definitions := TriominoPieceCatalog.generate_complete_set()
	for piece_id in definitions.size():
		var numbers := definitions[piece_id].duplicate()
		numbers.sort()
		if numbers == wanted:
			return piece_id
	return -1


func _cells_around(vertex: Vector2i) -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for column in range(vertex.x - 2, vertex.x + 3):
		for row in range(vertex.y - 2, vertex.y + 3):
			for kind in [UP, DOWN]:
				var cell := Vector3i(column, row, kind)
				if TriominoGrid.corners_of(cell).has(vertex):
					cells.append(cell)
	return cells


func _cell_touching_only(vertex: Vector2i) -> Vector3i:
	var center_corners := TriominoGrid.corners_of(CENTER)
	for cell in _cells_around(vertex):
		var shared := 0
		for corner in TriominoGrid.corners_of(cell):
			if center_corners.has(corner):
				shared += 1
		if shared == 1:
			return cell
	return CENTER


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
