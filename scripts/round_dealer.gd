class_name TriominoRoundDealer
extends RefCounted

var piece_well: Array[int] = []
var pieces_per_player := 7
var rng_seed := -1
# Keeps the rounds of a seeded match different from each other.
var round_offset := 0


func configure_for_player_count(player_count: int) -> void:
	pieces_per_player = 9 if player_count == 2 else 7


func deal(piece_count: int, player_order: Array[int]) -> Dictionary:
	var rng := _create_rng(0)

	var shuffled_piece_ids: Array[int] = []
	for piece_id in piece_count:
		shuffled_piece_ids.append(piece_id)
	_shuffle_ids(shuffled_piece_ids, rng)

	var generated_trays: Dictionary = {}
	var next_piece_index := 0
	for peer_id in player_order:
		var remaining_count := shuffled_piece_ids.size() - next_piece_index
		var deal_count := mini(pieces_per_player, maxi(remaining_count, 0))
		var tray_ids: Array[int] = []
		for offset in deal_count:
			tray_ids.append(shuffled_piece_ids[next_piece_index + offset])
		next_piece_index += deal_count
		generated_trays[peer_id] = tray_ids

	piece_well = shuffled_piece_ids.slice(next_piece_index)
	return generated_trays


func choose_starting_player(player_order: Array[int], piece_definitions: Array[Array]) -> int:
	if player_order.is_empty() or piece_definitions.is_empty():
		return -1
	if player_order.size() == 1:
		return player_order[0]

	# This mirrors the physical rule: everybody draws, the highest-value tile
	# starts, ties draw again, and all starting-draw tiles return to the well.
	var draw_pool: Array[int] = []
	for piece_id in piece_definitions.size():
		draw_pool.append(piece_id)
	_shuffle_ids(draw_pool, _create_rng(10_007))
	var next_draw_index := 0
	var tied_players: Array[int] = player_order.duplicate()
	while tied_players.size() > 1 and next_draw_index + tied_players.size() <= draw_pool.size():
		var best_value := -1
		var next_tie: Array[int] = []
		for peer_id in tied_players:
			var piece_id := draw_pool[next_draw_index]
			next_draw_index += 1
			var tile_value := 0
			for number in piece_definitions[piece_id]:
				tile_value += int(number)
			if tile_value > best_value:
				best_value = tile_value
				next_tie = [peer_id]
			elif tile_value == best_value:
				next_tie.append(peer_id)
		tied_players = next_tie
	return tied_players[0] if not tied_players.is_empty() else player_order[0]


func clear() -> void:
	piece_well.clear()

func has_pieces_in_well() -> bool:
	return !piece_well.is_empty()
	
func draw_piece_from_well() -> int:
	if piece_well.is_empty():
		return -1
	var piece_to_return: int = piece_well[0]
	piece_well.remove_at(0)
	return piece_to_return


func return_to_well(piece_ids: Array) -> void:
	piece_well.append_array(piece_ids)
	_shuffle_ids(piece_well, _create_rng(20_011))

func _shuffle_ids(piece_ids: Array[int], rng: RandomNumberGenerator) -> void:
	for index in piece_ids.size():
		var swap_index := rng.randi_range(index, piece_ids.size() - 1)
		var temporary_id := piece_ids[index]
		piece_ids[index] = piece_ids[swap_index]
		piece_ids[swap_index] = temporary_id


func _create_rng(seed_offset: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	if rng_seed >= 0:
		rng.seed = rng_seed + seed_offset + round_offset * 1_000_003
	else:
		# Online, nobody may work out the shuffle from the time it was made.
		rng.seed = Crypto.new().generate_random_bytes(8).decode_s64(0)
	return rng
