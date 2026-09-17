extends SceneTree

const PieceCatalog := preload("res://scripts/piece_catalog.gd")
const RoundDealer := preload("res://scripts/round_dealer.gd")


func _init() -> void:
	var dealer: TriominoRoundDealer = RoundDealer.new()
	var definitions: Array[Array] = PieceCatalog.generate_complete_set(5)
	var order: Array[int] = [1, 2]
	var seen: Dictionary = {}
	var first_host_seed := -1
	for seed_value in 100:
		dealer.rng_seed = seed_value
		var starter := dealer.choose_starting_player(order, definitions)
		seen[starter] = true
		if starter == 1 and first_host_seed < 0:
			first_host_seed = seed_value
	if not seen.has(1) or not seen.has(2):
		printerr("FAIL: Deterministic starting draws should allow either player to start.")
		quit(1)
		return
	print("Starting-player tests passed. First host seed: %d" % first_host_seed)
	quit(0)
