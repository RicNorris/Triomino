class_name TriominoGameHud
extends VBoxContainer

## The playing screen. The board owns the whole middle. Everything else sits in
## a row above or below it, so nothing can ever cover a tile.

const CARD_GAP := 6
# Below this width a player card drops its avatar and stacks its text.
const NARROW_CARD := 132.0
const WIDE_CARD := 190.0

var board: TriominoBoard
var player_cards := HBoxContainer.new()
var hand_tray := TriominoHandTray.new()
var status := TriominoStyle.label("", 17, TriominoStyle.SUN, true)
var instructions := TriominoStyle.label("", 14, TriominoStyle.LILAC, true)
var draw_button := TriominoStyle.chunky_button("", TriominoStyle.MINT, 64.0)
var fit_button := TriominoStyle.quiet_button("Fit")
var menu_button := TriominoStyle.quiet_button("")
## Drawn over everything, for tiles in motion.
var fx_layer := Control.new()
var is_portrait := false
## How much of the turn is left, from 0 to 1. Negative when nobody is counting.
var turn_left := -1.0:
	set(value):
		turn_left = value
		if is_instance_valid(_active_card):
			_active_card.queue_redraw()

var _message := VBoxContainer.new()
var _active_card: PanelContainer
# The tile being dragged, until it snaps to a spot.
var _drag_face := TriominoTileFace.new()
# Portrait: message and draw button above the hand. Landscape: on either side.
var _upper_row := HBoxContainer.new()
var _lower_row := HBoxContainer.new()


func _init(game_board: TriominoBoard) -> void:
	board = game_board
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("separation", 0)

	var top_padding := TriominoStyle.margin(10, 8, 10, 6)
	add_child(top_padding)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_padding.add_child(top_row)
	player_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_cards.add_theme_constant_override("separation", CARD_GAP)
	top_row.add_child(player_cards)
	fit_button.visible = false
	fit_button.pressed.connect(board.reset_view)
	board.auto_fit_changed.connect(func(is_on: bool) -> void: fit_button.visible = not is_on)
	top_row.add_child(fit_button)
	menu_button.draw.connect(_draw_menu_icon)
	top_row.add_child(menu_button)
	for button in [fit_button, menu_button]:
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	if board.get_parent() != null:
		board.reparent(self)
	else:
		add_child(board)
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var hand_panel := PanelContainer.new()
	var hand_style := TriominoStyle.box(TriominoStyle.SHADE, 0)
	hand_style.corner_radius_top_left = 26
	hand_style.corner_radius_top_right = 26
	hand_panel.add_theme_stylebox_override("panel", hand_style)
	add_child(hand_panel)
	var hand_padding := TriominoStyle.margin(14, 10, 14, 12)
	hand_panel.add_child(hand_padding)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	hand_padding.add_child(rows)
	for row in [_upper_row, _lower_row]:
		row.add_theme_constant_override("separation", 14)
		rows.add_child(row)

	_message.alignment = BoxContainer.ALIGNMENT_CENTER
	_message.add_theme_constant_override("separation", 0)
	_message.add_child(status)
	_message.add_child(instructions)
	# Room for the longest message, so the board never changes size mid-round.
	_message.custom_minimum_size.y = 68
	draw_button.custom_minimum_size.x = 104
	draw_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hand_tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lower_row.add_child(hand_tray)
	_upper_row.add_child(_message)
	_upper_row.add_child(draw_button)

	fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_face.visible = false
	_drag_face.set_look(0.9, 0.0, TriominoPiece.NO_TINT, TriominoPiece.SELECTED_GLOW)
	fx_layer.add_child(_drag_face)
	resized.connect(_apply_layout)
	_apply_layout()


func _apply_layout() -> void:
	is_portrait = size.y >= size.x
	var side_row := _upper_row if is_portrait else _lower_row
	if draw_button.get_parent() != side_row:
		_message.reparent(side_row)
		draw_button.reparent(side_row)
		if not is_portrait:
			_lower_row.move_child(_message, 0)
	_upper_row.visible = is_portrait
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL if is_portrait else Control.SIZE_FILL
	_message.custom_minimum_size.x = 0.0 if is_portrait else clampf(size.x * 0.22, 170.0, 300.0)
	hand_tray.custom_minimum_size.y = (
		clampf(size.y * 0.19, 120.0, 210.0) if is_portrait else clampf(size.y * 0.17, 96.0, 112.0)
	)


func show_message(title: String, detail: String, color: Color) -> void:
	status.text = title
	status.add_theme_color_override("font_color", color)
	instructions.text = detail
	instructions.visible = not detail.is_empty()


## Puts a tile in the hand and lets it be dragged to the board.
func add_tile(piece: TriominoPiece) -> void:
	hand_tray.add_child(piece)
	piece.dragged.connect(_on_tile_dragged.bind(piece))
	piece.dropped.connect(_on_tile_dropped.bind(piece))


func _on_tile_dragged(global_point: Vector2, piece: TriominoPiece) -> void:
	if board.selected_piece_id != piece.piece_id:
		return
	var is_snapped := board.preview_at(global_point)
	piece.modulate.a = 0.3
	_drag_face.visible = not is_snapped
	_drag_face.side = board.shown_tile_side()
	_drag_face.show_tile(piece.numbers, false)
	_drag_face.position = fx_layer.get_global_transform().affine_inverse() * global_point


func _on_tile_dropped(piece: TriominoPiece) -> void:
	piece.modulate.a = 1.0
	_drag_face.visible = false
	if board.selected_piece_id == piece.piece_id:
		board.place_here()
	board.stop_preview()


## Each player is {"id", "name", "tiles", "score", "active", "local"}.
func show_players(players: Array[Dictionary]) -> void:
	for child in player_cards.get_children():
		player_cards.remove_child(child)
		child.queue_free()
	if players.is_empty():
		return
	var available := size.x - 20.0 - TriominoStyle.TOUCH_SIZE * 2.0 - 16.0
	var card_width := minf(
		(available - CARD_GAP * (players.size() - 1)) / players.size(), WIDE_CARD
	)
	for index in players.size():
		var card := _player_card(players[index], index, card_width < NARROW_CARD)
		card.custom_minimum_size.x = 0.0 if is_portrait else card_width
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if is_portrait else Control.SIZE_FILL
		player_cards.add_child(card)


func card_of(player_id: int) -> Control:
	for card in player_cards.get_children():
		if card.get_meta("peer_id") == player_id:
			return card
	return null


func center_in_fx(control: Control) -> Vector2:
	return fx_layer.get_global_transform().affine_inverse() * control.get_global_rect().get_center()


func _player_card(player: Dictionary, index: int, is_narrow: bool) -> PanelContainer:
	var is_active: bool = player.active
	var text_color := TriominoStyle.INK if is_active else TriominoStyle.CREAM
	var card := PanelContainer.new()
	card.set_meta("peer_id", player.id)
	var color := TriominoStyle.player_color(index)
	var style := TriominoStyle.box(color if is_active else Color(TriominoStyle.SHADE, 0.55), 16, 6)
	style.border_color = Color.WHITE if is_active else color
	style.set_border_width_all(3 if is_active else 0)
	style.border_width_bottom = 3
	style.content_margin_left = 9 if is_narrow else 7
	style.content_margin_right = 9 if is_narrow else 13
	card.add_theme_stylebox_override("panel", style)
	if is_active:
		_active_card = card
		card.draw.connect(_draw_turn_left.bind(card, is_narrow))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)

	if not is_narrow:
		var avatar := PanelContainer.new()
		avatar.custom_minimum_size = Vector2(34, 34)
		avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		avatar.add_theme_stylebox_override("panel", TriominoStyle.box(TriominoStyle.CREAM if is_active else color, 17))
		var initial := TriominoStyle.label(player.name.left(1).to_upper(), 17, TriominoStyle.INK)
		initial.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		avatar.add_child(initial)
		row.add_child(avatar)

	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.add_theme_constant_override("separation", -2)
	row.add_child(identity)
	identity.add_child(TriominoStyle.name_label(player.name, 13 if is_narrow else 14, text_color))
	var numbers_row := HBoxContainer.new()
	numbers_row.add_theme_constant_override("separation", 4)
	identity.add_child(numbers_row)
	var score := TriominoStyle.label(str(player.score), 19 if is_narrow else 25, text_color)
	score.name = "Score"
	if is_narrow:
		score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		numbers_row.add_child(score)
	else:
		row.add_child(score)
	numbers_row.add_child(TriominoStyle.tile_icon(Color(text_color, 0.75), 11.0))
	numbers_row.add_child(TriominoStyle.label(str(player.tiles), 13, Color(text_color, 0.8)))
	return card


## A bar along the bottom of the card that shrinks as the turn runs out.
func _draw_turn_left(card: PanelContainer, is_narrow: bool) -> void:
	if turn_left < 0.0:
		return
	# Beside the round picture, not under it.
	var start := Vector2(14 if is_narrow else 50, card.size.y - 6)
	var length := (card.size.x - 14 - start.x) * minf(turn_left, 1.0)
	card.draw_line(start, start + Vector2(length, 0), TriominoStyle.INK, 4.0)


func _draw_menu_icon() -> void:
	if not menu_button.text.is_empty():
		return
	var middle := menu_button.size * 0.5
	for offset in [-7.0, 0.0, 7.0]:
		menu_button.draw_line(
			middle + Vector2(-10, offset), middle + Vector2(10, offset), TriominoStyle.LILAC, 3.0, true
		)
