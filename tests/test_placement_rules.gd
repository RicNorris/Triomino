extends SceneTree

var _failures := 0


func _init() -> void:
	var grid := TriominoGrid.new()
	_expect(grid.can_fit_anywhere([9, 9, 9]), "Every valid piece should be playable on an empty board")
	grid.place(TriominoGrid.ORIGIN, [1, 2, 3])

	# Counter-clockwise from the bottom corner of the downward neighbour.
	var matching_numbers: Array[Array] = [[2, 1, 4], [4, 3, 2], [3, 4, 1]]
	var shared_corner_indices: Array[int] = [0, 1, 2]
	for edge_index in 3:
		var neighbor := TriominoGrid.neighbors_of(TriominoGrid.ORIGIN)[edge_index]
		var numbers := _typed_numbers(matching_numbers[edge_index])
		_expect(grid.is_legal(neighbor, numbers), "Edge %d should accept matching numbers" % edge_index)
		numbers[shared_corner_indices[edge_index]] = 9
		_expect(not grid.is_legal(neighbor, numbers), "Edge %d should reject a mismatch" % edge_index)

	var requires_rotation: Array[int] = [1, 4, 2]
	var first_edge := TriominoGrid.neighbors_of(TriominoGrid.ORIGIN)[0]
	_expect(not grid.is_legal(first_edge, requires_rotation), "The fixture should not fit in its starting rotation")
	_expect(grid.can_fit_anywhere(requires_rotation), "A piece should be playable when another rotation fits")
	_expect(not grid.can_fit_anywhere([9, 9, 9]), "A piece with no matching rotation should not be playable")

	_test_single_tip_contact()
	if _failures == 0:
		print("Placement rule smoke tests passed.")
		quit()
	else:
		printerr("%d placement rule smoke test(s) failed." % _failures)
		quit(1)


func _test_single_tip_contact() -> void:
	var grid := TriominoGrid.new()
	# This upward tile touches the origin's top corner with its bottom-left tip,
	# and the downward tile opens the origin itself for play.
	grid.place(Vector3i(1, -1, TriominoGrid.UP), [7, 5, 8])
	grid.place(TriominoGrid.neighbors_of(TriominoGrid.ORIGIN)[1], [4, 2, 1])
	_expect(grid.is_legal(TriominoGrid.ORIGIN, [5, 1, 2]), "Equal touching tips should be legal")
	_expect(not grid.is_legal(TriominoGrid.ORIGIN, [6, 1, 2]), "Unequal touching tips should be rejected")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _typed_numbers(source: Array) -> Array[int]:
	var result: Array[int] = []
	for value in source:
		result.append(int(value))
	return result
