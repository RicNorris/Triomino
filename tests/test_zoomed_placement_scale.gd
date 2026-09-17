extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	var board: TriominoBoard = main.board

	board._view_zoom = 0.55
	board._apply_view_transform()
	board.commit_network_piece(0, [0, 0, 0], Vector2.ZERO, 0.0)
	for frame in 40:
		await process_frame
	var first_piece: TriominoPiece = board.placed_pieces[0].node
	_expect(
		first_piece.scale.distance_to(Vector2(0.55, 0.55)) < 0.001,
		"A piece placed while zoomed out should finish at the current board scale"
	)

	var candidate: Dictionary = board._candidate_across_edge(board.placed_pieces[0], 0)
	board.commit_network_piece(
		1,
		[0, 1, 0],
		candidate.center - board.size * 0.5,
		candidate.rotation
	)
	await process_frame
	board._view_zoom = 0.72
	board._apply_view_transform()
	for frame in 40:
		await process_frame
	for placed in board.placed_pieces:
		var placed_piece: TriominoPiece = placed.node
		_expect(
			placed_piece.scale.distance_to(Vector2(0.72, 0.72)) < 0.001,
			"Changing zoom during a placement animation should keep every piece at the new scale"
		)

	main.queue_free()
	if _failures == 0:
		print("Zoomed placement scale tests passed.")
		quit()
	else:
		printerr("%d zoomed placement scale test(s) failed." % _failures)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
