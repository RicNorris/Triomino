extends SceneTree

## Plays complete matches between computer opponents and checks that none gets
## stuck, no tile is ever lost or duplicated, and stronger levels win more.
##
## Runs everything by default. The parts are independent, so they can also run
## side by side, each with its own match count and first seed:
##   --script res://tests/test_bot_matches.gd -- <2|3|4|levels> [matches] [first_seed]

const Bot := preload("res://scripts/bot_player.gd")
const MAX_ACTIONS := 5000

var _failures := 0
var _rng := RandomNumberGenerator.new()
var _rounds := 0


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	var part := arguments[0] if arguments.size() > 0 else "all"
	var matches := int(arguments[1]) if arguments.size() > 1 else 100
	var first_seed := int(arguments[2]) if arguments.size() > 2 else 0
	_rng.seed = 7 + first_seed
	for player_count in [2, 3, 4]:
		if part in ["all", str(player_count)]:
			_play_mixed_levels(player_count, matches, first_seed)
	if part in ["all", "levels"]:
		_compare(Bot.Level.MEDIUM, Bot.Level.EASY, matches, first_seed)
		_compare(Bot.Level.HARD, Bot.Level.MEDIUM, matches, first_seed)
	if _failures == 0:
		print("Bot match tests passed.")
		quit()
	else:
		printerr("%d bot match test(s) failed." % _failures)
		quit(1)


func _play_mixed_levels(player_count: int, matches: int, first_seed: int) -> void:
	for target in [TriominoMatchEngine.QUICK_MATCH, TriominoMatchEngine.CLASSIC_TARGET]:
		_rounds = 0
		for index in matches:
			var ids: Array[int] = []
			var seats: Dictionary = {}
			for player_id in range(1, player_count + 1):
				ids.append(player_id)
				seats[player_id] = (player_id + index) % 3
			_play_match(ids, seats, target, first_seed + index)
		print("%d players, target %d: %d matches, %.1f rounds each" % [
			player_count, target, matches, float(_rounds) / matches
		])


func _compare(stronger: Bot.Level, weaker: Bot.Level, matches: int, first_seed: int) -> void:
	var wins := 0.0
	for index in matches:
		var winners := _play_match([1, 2], {1: stronger, 2: weaker}, 0, 50_000 + first_seed + index)
		if winners.has(1):
			wins += 1.0 / winners.size()
	var share := wins / matches
	print("%s beats %s in %.0f%% of matches" % [Bot.Level.keys()[stronger], Bot.Level.keys()[weaker], share * 100.0])
	_expect(share > 0.5, "The stronger level should win more often")


func _play_match(ids: Array[int], seats: Dictionary, target: int, match_seed: int) -> Array:
	var engine := TriominoMatchEngine.new()
	engine.dealer.rng_seed = match_seed
	var result := engine.start_match(ids, target)
	for action_count in MAX_ACTIONS:
		if engine.phase == TriominoMatchEngine.Phase.MATCH_OVER:
			_rounds += engine.round_number
			return result.events[-1].match_winner_ids
		if engine.phase == TriominoMatchEngine.Phase.ROUND_OVER:
			result = engine.start_next_round()
			continue
		var player_id := engine.current_player()
		var action := Bot.choose_action(engine.view_for(player_id), seats[player_id], _rng)
		if action.type == "play":
			result = engine.play(player_id, action.piece_id, action.numbers, action.cell)
		else:
			result = engine.draw(player_id)
		if not result.ok:
			_expect(false, "Seed %d: a bot's action was refused: %s" % [match_seed, result.error])
			return []
		var tile_total := engine.well_count() + engine.grid.tiles.size()
		for hand in engine.hands.values():
			tile_total += hand.size()
		if tile_total != 56:
			_expect(false, "Seed %d: %d tiles in play instead of 56" % [match_seed, tile_total])
			return []
	_expect(false, "Seed %d: the match never finished" % match_seed)
	return []


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
