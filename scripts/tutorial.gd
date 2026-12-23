class_name TriominoTutorial
extends Control

## A guided lesson on the real board with real tiles. Each step sets up a small
## table and waits for the player to make the one move it teaches.

signal finished
signal skipped

const PLAYER := 1
## Tiles are piece IDs from the catalog; "tiles" maps a cell to its numbers.
const STEPS: Array[Dictionary] = [
	{
		"title": "Match a side",
		"text": "Tap your tile, then tap the glowing spot. Or drag it there.",
		"tiles": {Vector3i(0, 0, 0): [3, 2, 4]},
		"hand": [47], "answer": 47, "cell": Vector3i(1, -1, 1),
		"praise": "You score the three numbers on the tile.",
	},
	{
		"title": "Which one fits?",
		"text": "Faded tiles don't fit anywhere. Play the bright one.",
		"tiles": {Vector3i(0, 0, 0): [3, 0, 5], Vector3i(0, 0, 1): [5, 5, 0], Vector3i(0, 1, 0): [5, 5, 2]},
		"hand": [13, 8, 34], "answer": 8, "cell": Vector3i(0, -1, 1),
		"praise": "Every corner that touches must match. The tile turns itself to fit.",
	},
	{
		"title": "Nothing fits",
		"text": "Draw a tile. It costs 5 points.",
		"tiles": {Vector3i(0, 0, 0): [3, 0, 0], Vector3i(0, 0, 1): [5, 0, 0]},
		"hand": [50, 27], "drawn": 16, "answer": 16, "cell": Vector3i(1, -1, 1),
		"praise": "You can draw up to three times in a turn.",
	},
	{
		"title": "Build a bridge",
		"text": "Match one side and touch another tile with the opposite corner.",
		"tiles": {
			Vector3i(0, 0, 0): [5, 4, 0], Vector3i(1, -1, 1): [0, 5, 5], Vector3i(0, 0, 1): [4, 0, 4],
			Vector3i(0, 1, 0): [0, 4, 0], Vector3i(1, 0, 1): [0, 2, 0], Vector3i(1, 1, 0): [2, 0, 3],
			Vector3i(2, 0, 1): [3, 3, 2], Vector3i(2, 0, 0): [2, 2, 3],
		},
		"hand": [39], "answer": 39, "cell": Vector3i(2, -1, 1),
		"praise": "Bridge! That's 40 extra points.",
	},
	{
		"title": "Close the circle",
		"text": "Six tiles around one point make a hexagon.",
		"tiles": {
			Vector3i(0, 0, 0): [3, 2, 4], Vector3i(0, 0, 1): [2, 4, 2], Vector3i(0, 1, 0): [4, 2, 5],
			Vector3i(1, 0, 1): [5, 5, 4], Vector3i(1, 0, 0): [4, 4, 5],
		},
		"hand": [49], "answer": 49, "cell": Vector3i(1, -1, 1),
		"praise": "Hexagon! That's 50 extra points.",
	},
	{
		"title": "Go out",
		"text": "This is your last tile. Play it before the others run out.",
		"tiles": {Vector3i(0, 0, 0): [2, 1, 5], Vector3i(0, 0, 1): [1, 5, 1], Vector3i(0, 1, 0): [5, 1, 5]},
		"hand": [44], "answer": 44, "cell": Vector3i(1, -1, 1), "others_hold": 14,
		"praise": "You get 25 more, plus the 14 points left in the other hands.",
	},
]

var hud: TriominoGameHud
var step_index := 0
var score := 0
var _sounds: TriominoSounds
var _scoring := TriominoScoring.new()
var _definitions := TriominoPieceCatalog.generate_complete_set()
var _draws := 0
var _is_step_done := false


func _init(sounds: TriominoSounds) -> void:
	_sounds = sounds
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = TriominoMenus.LAYER
	var background := TriominoStyle.table_glow()
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)
	TriominoStyle.fill_screen(background, self)
	hud = TriominoGameHud.new(TriominoBoard.new())
	add_child(hud)
	add_child(hud.fx_layer)
	hud.menu_button.text = "Skip"
	hud.menu_button.pressed.connect(skipped.emit)
	hud.board.placement_requested.connect(_on_placed)
	hud.draw_button.pressed.connect(_on_button_pressed)
	hud.resized.connect(_show_score)


func _ready() -> void:
	_begin_step()


func _begin_step() -> void:
	var step := STEPS[step_index]
	_draws = 0
	_is_step_done = false
	for piece in hud.hand_tray.visible_tiles():
		hud.hand_tray.remove_child(piece)
		piece.queue_free()
	hud.board.reset_board()
	for cell: Vector3i in step.tiles:
		hud.board.commit_network_piece(-1, TriominoPieceCatalog.typed_numbers(step.tiles[cell]), cell)
	hud.board.only_cell = step.cell
	hud.board.reset_view()
	for piece_id in step.hand:
		_add_to_hand(piece_id)
	hud.draw_button.text = "Draw"
	hud.draw_button.visible = step.has("drawn")
	hud.show_message(step.title, step.text, TriominoStyle.SUN)
	_show_score()


func _add_to_hand(piece_id: int) -> void:
	var piece := TriominoPiece.new()
	piece.configure(piece_id, TriominoPieceCatalog.typed_numbers(_definitions[piece_id]))
	piece.selected.connect(_on_tile_selected)
	piece.turn_requested.connect(_on_turn_requested.bind(piece))
	hud.add_tile(piece)
	piece.set_playability_indicator(true, hud.board.can_place_numbers_anywhere(piece.numbers))


func _on_tile_selected(piece: TriominoPiece) -> void:
	if _is_step_done:
		return
	for other in hud.hand_tray.visible_tiles():
		other.set_selected(other == piece)
	hud.board.select_piece(piece.piece_id, piece.numbers)
	_sounds.play("tap")


func _on_turn_requested(piece: TriominoPiece) -> void:
	piece.rotate_numbers_clockwise()
	hud.board.select_piece(piece.piece_id, piece.numbers)
	_sounds.play("turn")


func _on_placed(piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	var step := STEPS[step_index]
	var breakdown := _scoring.placement_score(numbers, hud.board.grid.features_at(cell), _draws)
	hud.board.commit_network_piece(piece_id, numbers, cell)
	for piece in hud.hand_tray.visible_tiles():
		if piece.piece_id == piece_id:
			piece.visible = false
	var points := int(breakdown.total)
	if step.has("others_hold"):
		points += _scoring.finishing_adjustment(PLAYER, {PLAYER: 0, 2: step.others_hold})
	score += points
	_is_step_done = true
	_sounds.play("bonus" if points >= 25 else "place")
	_sounds.vibrate(25)
	hud.show_message(tr("%+d points!") % points, step.praise, TriominoStyle.MINT)
	hud.draw_button.text = "Finish" if step_index == STEPS.size() - 1 else "Next"
	hud.draw_button.visible = true
	_show_score()
	TriominoStyle.punch(hud.card_of(PLAYER))


func _on_button_pressed() -> void:
	if not _is_step_done:
		_draws += 1
		hud.draw_button.visible = false
		_add_to_hand(STEPS[step_index].drawn)
		_sounds.play("draw")
		hud.show_message("Lucky! This one fits", "Play it on the glowing spot.", TriominoStyle.SUN)
		_show_score()
	elif step_index == STEPS.size() - 1:
		finished.emit()
	else:
		step_index += 1
		_begin_step()


func _show_score() -> void:
	hud.show_players([{
		"id": PLAYER, "name": tr("You"), "tiles": hud.hand_tray.visible_tiles().size(),
		"score": score, "active": true,
	}])
