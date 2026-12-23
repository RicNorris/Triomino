class_name TriominoBotPlayer
extends RefCounted

## Computer opponents. They decide from TriominoMatchEngine.view_for(), so they
## never see another player's tiles or the order of the well.

enum Level { EASY, MEDIUM, HARD }

## How many of the best-scoring moves HARD studies more closely.
const HARD_CANDIDATES := 8
const REPLY_WEIGHT := 0.6
const FOLLOW_UP_WEIGHT := 0.5


## Returns {"type": "play", "piece_id", "numbers", "cell"} or {"type": "draw"}.
static func choose_action(view: Dictionary, level: Level, rng: RandomNumberGenerator) -> Dictionary:
	var moves := legal_moves(view)
	if moves.is_empty():
		return {"type": "draw"}
	if level == Level.EASY:
		return moves[rng.randi_range(0, moves.size() - 1)]
	moves.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return left.points > right.points)
	if level == Level.MEDIUM or view.hand.size() == 1:
		return moves[0]
	return _best_considered_move(view, moves)


static func legal_moves(view: Dictionary) -> Array[Dictionary]:
	var moves: Array[Dictionary] = []
	var grid: TriominoGrid = view.grid
	var scoring := TriominoScoring.new()
	for cell in grid.open_cells():
		var bonus: int = scoring.placement_score([0, 0, 0], grid.features_at(cell)).total
		for piece_id in view.hand:
			var numbers := TriominoPieceCatalog.typed_numbers(view.definitions[piece_id])
			var value := scoring.tile_value(numbers)
			var tried: Array = []
			for turn in 3:
				if not tried.has(numbers) and grid.is_legal(cell, numbers):
					moves.append({
						"type": "play",
						"piece_id": piece_id,
						"numbers": numbers,
						"cell": cell,
						"points": value + bonus,
					})
				tried.append(numbers)
				numbers = TriominoGrid.rotate_numbers(numbers)
	return moves


## Weighs points now against what the next player is likely to score and what
## this hand could score afterwards.
static func _best_considered_move(view: Dictionary, moves: Array[Dictionary]) -> Dictionary:
	var next_player: int = view.order[(view.order.find(view.player_id) + 1) % view.order.size()]
	var unseen: Array = view.unseen_piece_ids
	var hold_chance := float(view.hand_counts[next_player]) / maxf(1.0, unseen.size())
	var best_move := moves[0]
	var best_value := -INF
	for move in moves.slice(0, HARD_CANDIDATES):
		var after: TriominoGrid = view.grid.copy()
		after.place(move.cell, move.numbers)
		var slots := _slots(after)
		var reply_points: Array[int] = []
		for piece_id in unseen:
			reply_points.append(_best_points(slots, view.definitions[piece_id]))
		reply_points.sort()
		reply_points.reverse()
		# Chance that the next player holds a tile but none of the better ones.
		var expected_reply := 0.0
		var none_better := 1.0
		for points in reply_points:
			expected_reply += none_better * hold_chance * points
			none_better *= 1.0 - hold_chance
		var follow_up := 0
		for piece_id in view.hand:
			if piece_id != move.piece_id:
				follow_up = maxi(follow_up, _best_points(slots, view.definitions[piece_id]))
		var value: float = move.points - REPLY_WEIGHT * expected_reply + FOLLOW_UP_WEIGHT * follow_up
		if value > best_value:
			best_value = value
			best_move = move
	return best_move


## The distinct corner requirements on the board, each with its best bonus.
static func _slots(grid: TriominoGrid) -> Dictionary:
	var scoring := TriominoScoring.new()
	var slots: Dictionary = {}
	for cell in grid.open_cells():
		var required := grid.required_numbers(cell)
		var bonus: int = scoring.placement_score([0, 0, 0], grid.features_at(cell)).total
		slots[required] = maxi(bonus, int(slots.get(required, 0)))
	return slots


static func _best_points(slots: Dictionary, definition: Array) -> int:
	var a: int = definition[0]
	var b: int = definition[1]
	var c: int = definition[2]
	var best_bonus := -1
	for required in slots:
		var bonus: int = slots[required]
		if bonus <= best_bonus:
			continue
		var x: int = required[0]
		var y: int = required[1]
		var z: int = required[2]
		if (
			((x < 0 or x == a) and (y < 0 or y == b) and (z < 0 or z == c))
			or ((x < 0 or x == b) and (y < 0 or y == c) and (z < 0 or z == a))
			or ((x < 0 or x == c) and (y < 0 or y == a) and (z < 0 or z == b))
		):
			best_bonus = bonus
	return 0 if best_bonus < 0 else a + b + c + best_bonus
