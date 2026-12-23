class_name TriominoMatchEngine
extends RefCounted

## The referee. Owns the tiles, turns, scores and rounds of one match and knows
## nothing about the UI or the network.
##
## Every action returns {"ok": bool, "error": String, "events": Array}. Events
## describe what happened, in order, so any front end can replay them.

enum Phase { IDLE, PLAYING, ROUND_OVER, MATCH_OVER }

const MAX_DRAWS := 3
const QUICK_MATCH := 0
const CLASSIC_TARGET := 400

var phase := Phase.IDLE
## QUICK_MATCH plays a single round. Otherwise rounds repeat until a round ends
## with someone at or above this score.
var target_score := QUICK_MATCH
var round_number := 0
var order: Array[int] = []
var scores: Dictionary = {}
var hands: Dictionary = {}
var turn_index := 0
var draws_this_turn := 0
var grid := TriominoGrid.new()
var dealer := TriominoRoundDealer.new()
var scoring := TriominoScoring.new()
var definitions: Array[Array] = TriominoPieceCatalog.generate_complete_set()


func reset() -> void:
	phase = Phase.IDLE
	round_number = 0
	order.clear()
	scores.clear()
	hands.clear()
	turn_index = 0
	draws_this_turn = 0
	grid.clear()
	dealer.clear()


func start_match(player_ids: Array[int], new_target_score: int = QUICK_MATCH) -> Dictionary:
	if player_ids.size() < 2 or player_ids.size() > 4:
		return _refuse("A match needs two to four players.")
	reset()
	target_score = new_target_score
	order = player_ids.duplicate()
	for player_id in order:
		scores[player_id] = 0
	return _start_round()


func start_next_round() -> Dictionary:
	if phase != Phase.ROUND_OVER:
		return _refuse("The current round is not over.")
	return _start_round()


func _start_round() -> Dictionary:
	round_number += 1
	grid.clear()
	draws_this_turn = 0
	dealer.round_offset = round_number - 1
	dealer.configure_for_player_count(order.size())
	var starter := dealer.choose_starting_player(order, definitions)
	var starter_index := order.find(starter)
	order = order.slice(starter_index) + order.slice(0, starter_index)
	turn_index = 0
	hands = dealer.deal(definitions.size(), order)
	phase = Phase.PLAYING
	return _accept([{
		"type": "round_started",
		"round": round_number,
		"target": target_score,
		"order": order.duplicate(),
		"scores": scores.duplicate(),
		"hands": hands.duplicate(true),
		"well_count": well_count(),
	}])


func is_match_active() -> bool:
	return phase == Phase.PLAYING or phase == Phase.ROUND_OVER


func current_player() -> int:
	return order[turn_index] if phase == Phase.PLAYING else -1


func well_count() -> int:
	return dealer.piece_well.size()


func numbers_of(piece_id: int) -> Array[int]:
	return TriominoPieceCatalog.typed_numbers(definitions[piece_id])


func has_playable_tile(player_id: int) -> bool:
	for piece_id in hands.get(player_id, []):
		if grid.can_fit_anywhere(numbers_of(piece_id)):
			return true
	return false


## What this player is allowed to know: their own hand and public information.
func view_for(player_id: int) -> Dictionary:
	var hand: Array = hands.get(player_id, [])
	var hand_counts: Dictionary = {}
	for other_id in hands:
		hand_counts[other_id] = hands[other_id].size()
	var hidden: Array[int] = dealer.piece_well.duplicate()
	for other_id in hands:
		if other_id != player_id:
			hidden.append_array(hands[other_id])
	# Sorted, so the list says which tiles are unseen but not where they are.
	hidden.sort()
	return {
		"player_id": player_id,
		"hand": hand.duplicate(),
		"hand_counts": hand_counts,
		"order": order.duplicate(),
		"unseen_piece_ids": hidden,
		"well_count": well_count(),
		"draws_this_turn": draws_this_turn,
		"grid": grid.copy(),
		"definitions": definitions,
	}


func play(player_id: int, piece_id: int, numbers: Array[int], cell: Vector3i) -> Dictionary:
	if phase != Phase.PLAYING or player_id != current_player():
		return _refuse("It is not your turn.")
	if not hands[player_id].has(piece_id):
		return _refuse("That piece is not in your tray.")
	if not TriominoPieceCatalog.is_valid_rotation(definitions[piece_id], numbers):
		return _refuse("That piece rotation is invalid.")
	if not grid.is_legal(cell, numbers):
		return _refuse("That placement does not match the board.")

	var breakdown := scoring.placement_score(numbers, grid.features_at(cell), draws_this_turn)
	grid.place(cell, numbers)
	hands[player_id].erase(piece_id)
	scores[player_id] += int(breakdown.total)
	_advance_turn()
	var events: Array = [{
		"type": "placed",
		"player_id": player_id,
		"piece_id": piece_id,
		"numbers": numbers.duplicate(),
		"cell": cell,
		"breakdown": breakdown,
		"scores": scores.duplicate(),
		"turn_index": turn_index,
	}]
	if hands[player_id].is_empty():
		var adjustment := scoring.finishing_adjustment(player_id, _hand_values())
		_end_round(events, "empty_tray", {player_id: adjustment}, player_id)
	else:
		_skip_blocked_turns(events)
	return _accept(events)


func draw(player_id: int) -> Dictionary:
	if phase != Phase.PLAYING or player_id != current_player():
		return _refuse("It is not your turn.")
	if draws_this_turn >= MAX_DRAWS:
		return _refuse("You have already drawn three tiles this turn.")
	if well_count() == 0:
		return _refuse("The piece well is empty.")

	var piece_id := dealer.draw_piece_from_well()
	hands[player_id].append(piece_id)
	draws_this_turn += 1
	var events: Array = [{
		"type": "drawn",
		"player_id": player_id,
		"piece_id": piece_id,
		"well_count": well_count(),
	}]
	var out_of_draws := draws_this_turn == MAX_DRAWS or well_count() == 0
	if out_of_draws and not has_playable_tile(player_id):
		_pass_turn(events, scoring.draw_penalty(draws_this_turn, true))
		_skip_blocked_turns(events)
	return _accept(events)


## A leaver's tiles go back into the well. The last player left wins.
func remove_player(player_id: int) -> Dictionary:
	var index := order.find(player_id)
	if index < 0 or not is_match_active():
		return _refuse("That player is not in the match.")
	var was_current := phase == Phase.PLAYING and index == turn_index
	order.remove_at(index)
	dealer.return_to_well(hands.get(player_id, []))
	hands.erase(player_id)
	scores.erase(player_id)
	if index < turn_index:
		turn_index -= 1
	turn_index %= order.size()
	if was_current:
		draws_this_turn = 0
	var events: Array = [{
		"type": "player_left",
		"player_id": player_id,
		"order": order.duplicate(),
		"scores": scores.duplicate(),
		"turn_index": turn_index,
		"draws_this_turn": draws_this_turn,
		"well_count": well_count(),
	}]
	if order.size() == 1:
		_end_round(events, "opponents_left", {}, order[0])
	return _accept(events)


## Everything needed to continue the match later.
func save_data() -> Dictionary:
	var placed: Array = []
	for cell in grid.tiles:
		placed.append([cell, grid.tiles[cell].duplicate()])
	return {
		"phase": phase,
		"target": target_score,
		"round": round_number,
		"order": order.duplicate(),
		"scores": scores.duplicate(),
		"hands": hands.duplicate(true),
		"well": dealer.piece_well.duplicate(),
		"placed": placed,
		"turn_index": turn_index,
		"draws": draws_this_turn,
	}


## Continues a match from save_data(). Returns false, with no match running, if
## the data is damaged or could not come from a real match.
func load_data(data: Dictionary) -> bool:
	reset()
	if _load_checked(data):
		return true
	reset()
	return false


func _load_checked(data: Dictionary) -> bool:
	for key in ["phase", "target", "round", "turn_index", "draws"]:
		if not data.get(key) is int:
			return false
	for key in ["order", "well", "placed"]:
		if not data.get(key) is Array:
			return false
	if not data.get("scores") is Dictionary or not data.get("hands") is Dictionary:
		return false
	if not data.phase in [Phase.PLAYING, Phase.ROUND_OVER]:
		return false

	# Every tile must be in exactly one place.
	var seen: Dictionary = {}
	for player_id in data.order:
		if not player_id is int or order.has(player_id):
			return false
		var hand: Variant = data.hands.get(player_id)
		if not data.scores.get(player_id) is int or not hand is Array or not _see_tiles(hand, seen):
			return false
		if hand.is_empty() and data.phase == Phase.PLAYING:
			return false
		order.append(player_id)
		scores[player_id] = data.scores[player_id]
		hands[player_id] = TriominoPieceCatalog.typed_numbers(hand)
	if order.size() < 2 or order.size() > 4 or not _see_tiles(data.well, seen):
		return false
	dealer.piece_well = TriominoPieceCatalog.typed_numbers(data.well)
	for tile in data.placed:
		if not tile is Array or tile.size() != 2 or not tile[0] is Vector3i or not tile[1] is Array:
			return false
		if not tile[1].all(func(number: Variant) -> bool: return number is int):
			return false
		var numbers := TriominoPieceCatalog.typed_numbers(tile[1])
		if not _see_tiles([piece_id_of(numbers)], seen) or not grid.is_legal(tile[0], numbers):
			return false
		grid.place(tile[0], numbers)
	if seen.size() != definitions.size():
		return false

	if data.turn_index < 0 or data.turn_index >= order.size():
		return false
	if data.draws < 0 or data.draws > MAX_DRAWS or data.round < 1:
		return false
	phase = data.phase
	target_score = data.target
	round_number = data.round
	turn_index = data.turn_index
	draws_this_turn = data.draws
	return true


func _see_tiles(piece_ids: Array, seen: Dictionary) -> bool:
	for piece_id in piece_ids:
		if not piece_id is int or piece_id < 0 or piece_id >= definitions.size() or seen.has(piece_id):
			return false
		seen[piece_id] = true
	return true


## The tile with these numbers, turned any way, or -1.
func piece_id_of(numbers: Array[int]) -> int:
	for piece_id in definitions.size():
		if TriominoPieceCatalog.is_valid_rotation(definitions[piece_id], numbers):
			return piece_id
	return -1


func _advance_turn() -> void:
	turn_index = (turn_index + 1) % order.size()
	draws_this_turn = 0


func _pass_turn(events: Array, penalty: int) -> void:
	var player_id := current_player()
	scores[player_id] -= penalty
	_advance_turn()
	events.append({
		"type": "passed",
		"player_id": player_id,
		"penalty": penalty,
		"scores": scores.duplicate(),
		"turn_index": turn_index,
	})


## With an empty well, players who cannot move are skipped for free. If nobody
## can move, the round is blocked.
func _skip_blocked_turns(events: Array) -> void:
	if well_count() > 0:
		return
	var anyone_can_move := false
	for player_id in order:
		if has_playable_tile(player_id):
			anyone_can_move = true
			break
	if not anyone_can_move:
		_end_round(events, "blocked", scoring.blocked_adjustments(_hand_values()), -1)
		return
	while not has_playable_tile(current_player()):
		_pass_turn(events, 0)


func _hand_values() -> Dictionary:
	var values: Dictionary = {}
	for player_id in order:
		values[player_id] = scoring.hand_value(hands[player_id], definitions)
	return values


func _end_round(events: Array, reason: String, adjustments: Dictionary, round_winner_id: int) -> void:
	var remaining_values := _hand_values()
	for player_id in adjustments:
		scores[player_id] += int(adjustments[player_id])
	var best_score: int = scores.values().max()
	var match_over := (
		target_score == QUICK_MATCH
		or best_score >= target_score
		or reason == "opponents_left"
	)
	var match_winner_ids: Array[int] = []
	if match_over:
		for player_id in order:
			if scores[player_id] == best_score:
				match_winner_ids.append(player_id)
	phase = Phase.MATCH_OVER if match_over else Phase.ROUND_OVER
	events.append({
		"type": "round_ended",
		"round": round_number,
		"target": target_score,
		"end_reason": reason,
		"round_winner_id": round_winner_id,
		"scores": scores.duplicate(),
		"score_adjustments": adjustments,
		"remaining_values": remaining_values,
		"match_over": match_over,
		"match_winner_ids": match_winner_ids,
	})


func _accept(events: Array) -> Dictionary:
	return {"ok": true, "error": "", "events": events}


func _refuse(error: String) -> Dictionary:
	return {"ok": false, "error": error, "events": []}
