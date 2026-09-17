class_name TriominoScoring
extends RefCounted

const BRIDGE_BONUS := 40
const HEXAGON_BONUSES := {1: 50, 2: 60, 3: 70}


func tile_value(piece_numbers: Array[int]) -> int:
	var points := 0
	for number in piece_numbers:
		points += number
	return points


func placement_score(piece_numbers: Array[int], board_features: Dictionary, player_draw_count: int = 0) -> Dictionary:
	var tile_points := tile_value(piece_numbers)
	var bonus := 0
	var bonus_label := ""
	var hexagon_count := int(board_features.get("hexagons", 0))
	# The extra 10-point penalty only applies when all three draws fail. A tile
	# played after the third draw therefore costs 15 points, not 25.
	var penalty_points := draw_penalty(player_draw_count, false)
	if hexagon_count > 0:
		bonus = int(HEXAGON_BONUSES.get(hexagon_count, 0))
		bonus_label = ["", "hexagon", "double hexagon", "triple hexagon"][hexagon_count]
	elif board_features.get("bridge", false):
		bonus = BRIDGE_BONUS
		bonus_label = "bridge"
	return {
		"tile_points": tile_points,
		"bonus": bonus,
		"bonus_label": bonus_label,
		"draw_penalty": penalty_points,
		"total": tile_points + bonus - penalty_points,
		"bridge": bool(board_features.get("bridge", false)),
		"hexagons": hexagon_count
	}

func draw_penalty(player_draw_count: int, failed_after_three: bool = false) -> int:
	var charged_draws := clampi(player_draw_count, 0, 3)
	var penalty_points := charged_draws * 5
	if failed_after_three and charged_draws == 3:
		penalty_points += 10
	return penalty_points


func remaining_tray_value(
	tray_piece_ids: Array,
	used_piece_ids: Dictionary,
	piece_definitions: Array[Array]
) -> int:
	var total := 0
	for piece_id_value in tray_piece_ids:
		var piece_id := int(piece_id_value)
		if used_piece_ids.has(piece_id) or piece_id < 0 or piece_id >= piece_definitions.size():
			continue
		total += tile_value(TriominoPieceCatalog.typed_numbers(piece_definitions[piece_id]))
	return total


func finishing_adjustment(finisher_peer_id: int, remaining_values: Dictionary) -> int:
	var adjustment := 25
	for peer_id in remaining_values:
		if int(peer_id) != finisher_peer_id:
			adjustment += int(remaining_values[peer_id])
	return adjustment


func blocked_round_winner(player_order: Array, remaining_values: Dictionary) -> int:
	var winner_peer_id := -1
	var lowest_value := 1_000_000
	for peer_id in player_order:
		var remaining_value := int(remaining_values.get(peer_id, 0))
		if remaining_value < lowest_value:
			lowest_value = remaining_value
			winner_peer_id = peer_id
	return winner_peer_id


func blocked_round_adjustment(winner_peer_id: int, remaining_values: Dictionary) -> int:
	var adjustment := -int(remaining_values.get(winner_peer_id, 0))
	for peer_id in remaining_values:
		if int(peer_id) != winner_peer_id:
			adjustment += int(remaining_values[peer_id])
	return adjustment
