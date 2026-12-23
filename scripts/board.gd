class_name TriominoBoard
extends Control

signal piece_committed(piece_id: int)
signal placed_count_changed(count: int)
## The player tapped an open spot where the selected tile does not fit.
signal placement_rejected
signal placement_requested(piece_id: int, numbers: Array[int], cell: Vector3i)
## True while the view follows the layout by itself.
signal auto_fit_changed(is_on: bool)

const PieceScene := preload("res://scripts/triomino_piece.gd")
const TILE_SIDE := 116.0
const TILE_BOX := Vector2(138.0, 126.0)
# How far from a spot a pointer still counts as on it, in screen units.
const POINTER_REACH := 46.0
# Movement beyond this is a drag, not a tap.
const TAP_SLOP := 12.0
const LEGAL_COLOR := Color("#7dffb2")
const START_COLOR := Color(1.0, 1.0, 1.0, 0.28)
const SHADOW_COLOR := Color(0.07, 0.04, 0.2, 0.35)
const MIN_ZOOM := 0.2
const MAX_ZOOM := 1.8
# The closest the automatic view gets, so the first tiles are not enormous.
const MAX_FIT_ZOOM := 1.15
# Clear space around the layout and its open spots, in tile sides.
const FIT_MARGIN := 0.08
const DROP_SECONDS := 0.42
const ZOOM_STEP := 1.14

var selected_piece_id := -1
var selected_numbers: Array[int] = []
# Each entry is {"node", "piece_id", "numbers", "cell"}.
var placed_pieces: Array[Dictionary] = []
var grid := TriominoGrid.new()
## When set, only this cell accepts a tile. The tutorial uses it.
var only_cell: Variant = null
# Spots for the selected tile: cell -> its numbers, turned to fit there.
var _fits: Dictionary = {}
# The spot under the pointer, or null.
var _candidate: Variant = null
# In screen units. INF while nothing is pointing at the board.
var _pointer := Vector2.INF
var _ghost: TriominoPiece
var _view_zoom := 1.0
var _view_offset := Vector2.ZERO
# Off after the player zooms or pans, on again with Fit or a new round.
var _auto_fit := true:
	set(value):
		if _auto_fit != value:
			_auto_fit = value
			auto_fit_changed.emit(value)
var _view_tween: Tween
var _is_pressed := false
var _is_panning := false
var _press_position := Vector2.ZERO
# Fingers on the board: index -> position.
var _touches: Dictionary = {}
var _drop_tweens: Dictionary = {}


func _ready() -> void:
	clip_contents = true
	resized.connect(_on_resized)
	mouse_exited.connect(_point_at.bind(Vector2.INF))
	_create_ghost()
	queue_redraw()


func select_piece(piece_id: int, numbers: Array[int]) -> void:
	selected_piece_id = piece_id
	selected_numbers = numbers.duplicate()
	_fits = grid.fitting_cells(numbers)
	if only_cell != null:
		_fits = {only_cell: _fits[only_cell]} if _fits.has(only_cell) else {}
	_update_candidate()
	queue_redraw()


func clear_selection() -> void:
	selected_piece_id = -1
	selected_numbers.clear()
	_fits.clear()
	_update_candidate()
	queue_redraw()


func reset_board() -> void:
	for drop_tween: Tween in _drop_tweens.values():
		if drop_tween != null and drop_tween.is_valid():
			drop_tween.kill()
	_drop_tweens.clear()
	for placed in placed_pieces:
		var node: TriominoPiece = placed.node
		node.queue_free()
	placed_pieces.clear()
	grid.clear()
	clear_selection()
	_auto_fit = true
	_fit_view(false)
	placed_count_changed.emit(0)
	queue_redraw()


func reset_view() -> void:
	_auto_fit = true
	_fit_view(true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		if _touches.size() > 1:
			_is_pressed = false
			_is_panning = false
	elif event is InputEventScreenDrag:
		_on_finger_moved(event.index, event.position)
	elif event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion and _touches.size() < 2:
		_on_mouse_moved(event)


## A finger also arrives here as the left mouse button.
func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var step := ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
				_zoom_by_hand(event.position, event.position, _view_zoom * step)
		MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
			_is_panning = event.pressed
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_is_pressed = true
				_press_position = event.position
				_point_at(event.position)
			else:
				if _is_pressed and not _is_panning:
					_tap(event.position)
				_is_pressed = false
				_is_panning = false
				if event.device == InputEvent.DEVICE_ID_EMULATION:
					_point_at(Vector2.INF)
	accept_event()


func _on_mouse_moved(event: InputEventMouseMotion) -> void:
	if _is_pressed and not _is_panning and event.position.distance_to(_press_position) > TAP_SLOP:
		_is_panning = true
		_view_offset += event.position - _press_position - event.relative
	if _is_panning:
		_take_manual_control()
		_view_offset += event.relative
		_apply_view_transform()
		queue_redraw()
		accept_event()
	_point_at(event.position)


## Two fingers zoom and move the board together.
func _on_finger_moved(index: int, finger_position: Vector2) -> void:
	if not _touches.has(index):
		return
	var before := _pinch()
	_touches[index] = finger_position
	if _touches.size() < 2:
		return
	var after := _pinch()
	if before.z > 1.0:
		_zoom_by_hand(
			Vector2(before.x, before.y), Vector2(after.x, after.y), _view_zoom * after.z / before.z
		)
	accept_event()


## The point between the first two fingers, and in z how far apart they are.
func _pinch() -> Vector3:
	if _touches.size() < 2:
		return Vector3.ZERO
	var first: Vector2 = _touches.values()[0]
	var second: Vector2 = _touches.values()[1]
	var middle := (first + second) * 0.5
	return Vector3(middle.x, middle.y, first.distance_to(second))


func _tap(screen_position: Vector2) -> void:
	_point_at(screen_position)
	if selected_piece_id < 0:
		return
	if place_here():
		return
	var world := _screen_to_world(screen_position)
	for cell: Vector3i in grid.open_cells():
		if world.distance_to(_cell_center(cell)) < _reach():
			placement_rejected.emit()
			return


## Moves the preview to a point on the screen, for a tile dragged from the hand.
## Returns true when the tile would land there.
func preview_at(global_point: Vector2) -> bool:
	if get_global_rect().has_point(global_point):
		_point_at(get_global_transform().affine_inverse() * global_point)
	else:
		_point_at(Vector2.INF)
	return _candidate != null


## Plays the selected tile where the preview is. Returns false without one.
func place_here() -> bool:
	if _candidate == null:
		return false
	var numbers: Array[int] = _fits[_candidate]
	placement_requested.emit(selected_piece_id, numbers.duplicate(), _candidate)
	return true


func stop_preview() -> void:
	_point_at(Vector2.INF)


## Size of a tile as it appears now, for a tile dragged over the board.
func shown_tile_side() -> float:
	return TILE_SIDE * _view_zoom


func _draw() -> void:
	draw_set_transform(
		_view_offset + size * 0.5 * (1.0 - _view_zoom), 0.0, Vector2(_view_zoom, _view_zoom)
	)
	for cell: Vector3i in grid.tiles:
		var shadow := _slot_shape(cell, 1.0)
		for index in shadow.size():
			shadow[index] += Vector2(0, 9)
		draw_colored_polygon(shadow, SHADOW_COLOR)
	if selected_piece_id >= 0 or grid.is_empty():
		_draw_open_slots()


## Shows only the spots where the selected tile fits, in any rotation.
func _draw_open_slots() -> void:
	if selected_piece_id < 0:
		_draw_slot(TriominoGrid.ORIGIN, START_COLOR, false)
		return
	for cell: Vector3i in _fits:
		_draw_slot(cell, LEGAL_COLOR, true)


func _draw_slot(cell: Vector3i, color: Color, is_filled: bool) -> void:
	var shape := _slot_shape(cell, 0.84)
	if is_filled:
		draw_colored_polygon(shape, Color(color, 0.25))
	shape.append(shape[0])
	shape.append(shape[1])
	draw_polyline(shape, color, 5.0 if is_filled else 3.5, true)


## A triangle with softened corners filling this share of a cell.
func _slot_shape(cell: Vector3i, share: float) -> PackedVector2Array:
	var vertices := TriominoPiece.get_triangle_vertices(
		_cell_center(cell), TILE_SIDE * share, TriominoGrid.rotation_degrees_of(cell)
	)
	var shape := PackedVector2Array()
	for index in 3:
		var corner := vertices[index]
		var before := corner.lerp(vertices[(index + 2) % 3], 0.14)
		var after := corner.lerp(vertices[(index + 1) % 3], 0.14)
		for step in 5:
			shape.append(before.bezier_interpolate(before.lerp(corner, 0.67), after.lerp(corner, 0.67), after, step / 4.0))
	return shape


func _point_at(screen_position: Vector2) -> void:
	_pointer = screen_position
	_update_candidate()


## In board units. Never less than most of a tile, however far in the view is.
func _reach() -> float:
	return maxf(POINTER_REACH / _view_zoom, TILE_SIDE * 0.5)


func _update_candidate() -> void:
	_candidate = null
	if _pointer.is_finite():
		var world := _screen_to_world(_pointer)
		# The first tile always goes in the centre, wherever the pointer is.
		var best_distance := INF if grid.is_empty() else _reach()
		for cell: Vector3i in _fits:
			var distance := world.distance_to(_cell_center(cell))
			if distance < best_distance:
				best_distance = distance
				_candidate = cell
	_update_ghost()


func _cell_center(cell: Vector3i) -> Vector2:
	return size * 0.5 + TriominoGrid.center_of(cell, TILE_SIDE)


func can_place_numbers_anywhere(piece_numbers: Array[int]) -> bool:
	return grid.can_fit_anywhere(piece_numbers)


func commit_network_piece(piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	grid.place(cell, numbers)
	_place_piece(piece_id, numbers, cell)


func _place_piece(piece_id: int, numbers: Array[int], cell: Vector3i) -> void:
	var piece := PieceScene.new() as TriominoPiece
	piece.interactive = false
	piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
	piece.custom_minimum_size = TILE_BOX
	piece.size = TILE_BOX
	piece.configure(piece_id, numbers, TILE_SIDE, TriominoGrid.rotation_degrees_of(cell))
	add_child(piece)
	placed_pieces.append({
		"node": piece,
		"piece_id": piece_id,
		"numbers": numbers.duplicate(),
		"cell": cell,
	})
	_update_piece_transform(piece, _cell_center(cell))
	if piece.is_inside_tree():
		piece.pivot_offset = piece.size * 0.5
		var target_scale := Vector2(_view_zoom, _view_zoom)
		piece.scale = target_scale * 0.28
		piece.rotation_degrees = -12.0 if piece_id % 2 == 0 else 12.0
		piece.modulate.a = 0.0
		var drop_tween := piece.create_tween().set_parallel(true)
		drop_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		drop_tween.tween_property(piece, "scale", target_scale, DROP_SECONDS)
		drop_tween.tween_property(piece, "rotation_degrees", 0.0, DROP_SECONDS)
		drop_tween.tween_property(piece, "modulate:a", 1.0, 0.24)
		var piece_instance_id := piece.get_instance_id()
		_drop_tweens[piece_instance_id] = drop_tween
		drop_tween.finished.connect(func() -> void:
			_drop_tweens.erase(piece_instance_id)
		)
	clear_selection()
	_follow_new_tile(cell)
	piece_committed.emit(piece_id)
	placed_count_changed.emit(placed_pieces.size())
	queue_redraw()


func _create_ghost() -> void:
	_ghost = PieceScene.new() as TriominoPiece
	_ghost.interactive = false
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost.preview_alpha = 0.8
	_ghost.custom_minimum_size = TILE_BOX
	_ghost.size = TILE_BOX
	_ghost.visible = false
	add_child(_ghost)


func _update_ghost() -> void:
	_ghost.visible = _candidate != null
	if _candidate == null:
		return
	_ghost.configure(selected_piece_id, _fits[_candidate], TILE_SIDE, TriominoGrid.rotation_degrees_of(_candidate))
	_update_piece_transform(_ghost, _cell_center(_candidate))
	move_child(_ghost, get_child_count() - 1)


func _on_resized() -> void:
	if _auto_fit:
		_fit_view(false)
	_apply_view_transform()
	_update_candidate()
	queue_redraw()


## Every tile and every spot where one could go, relative to the board's centre.
func _layout_bounds() -> Rect2:
	var cells: Array = grid.tiles.keys() + grid.open_cells()
	var bounds := _cell_bounds(cells[0])
	for cell: Vector3i in cells:
		bounds = bounds.merge(_cell_bounds(cell))
	return bounds.grow(TILE_SIDE * FIT_MARGIN)


func _cell_bounds(cell: Vector3i) -> Rect2:
	var center := TriominoGrid.center_of(cell, TILE_SIDE)
	var bounds := Rect2(center, Vector2.ZERO)
	for vertex in TriominoPiece.get_triangle_vertices(center, TILE_SIDE, TriominoGrid.rotation_degrees_of(cell)):
		bounds = bounds.expand(vertex)
	return bounds


func _is_in_view(bounds: Rect2) -> bool:
	var on_screen := Rect2(size * 0.5 + _view_offset + bounds.position * _view_zoom, bounds.size * _view_zoom)
	return Rect2(Vector2.ZERO, size).grow(1.0).encloses(on_screen)


## Moves the view only when it has to, so the board does not jump every turn.
func _follow_new_tile(cell: Vector3i) -> void:
	if _auto_fit and not _is_in_view(_layout_bounds()):
		_fit_view(true, DROP_SECONDS)
	elif not _auto_fit and not _is_in_view(_cell_bounds(cell)):
		_auto_fit = true
		_fit_view(true, DROP_SECONDS)


func _fit_view(animate: bool, delay: float = 0.0) -> void:
	_stop_view_tween()
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var bounds := _layout_bounds()
	var zoom := clampf(minf(size.x / bounds.size.x, size.y / bounds.size.y), MIN_ZOOM, MAX_FIT_ZOOM)
	var target := Vector3(-bounds.get_center().x * zoom, -bounds.get_center().y * zoom, zoom)
	if not animate or not is_inside_tree():
		_set_view(target)
		return
	_view_tween = create_tween()
	_view_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var start := Vector3(_view_offset.x, _view_offset.y, _view_zoom)
	_view_tween.tween_method(_set_view, start, target, 0.45).set_delay(delay)


## x and y are the offset, z is the zoom.
func _set_view(view: Vector3) -> void:
	_view_offset = Vector2(view.x, view.y)
	_view_zoom = view.z
	_apply_view_transform()
	queue_redraw()


func _stop_view_tween() -> void:
	if _view_tween != null and _view_tween.is_valid():
		_view_tween.kill()


func _take_manual_control() -> void:
	_auto_fit = false
	_stop_view_tween()


## Zooms so that the board point under `from` ends up under `to`.
func _zoom_by_hand(from: Vector2, to: Vector2, requested_zoom: float) -> void:
	_take_manual_control()
	var world_point := _screen_to_world(from)
	_view_zoom = clampf(requested_zoom, MIN_ZOOM, MAX_ZOOM)
	_view_offset = to - size * 0.5 - (world_point - size * 0.5) * _view_zoom
	_apply_view_transform()
	_update_candidate()
	queue_redraw()


func _world_to_screen(world_point: Vector2) -> Vector2:
	return size * 0.5 + _view_offset + (world_point - size * 0.5) * _view_zoom


func _screen_to_world(screen_point: Vector2) -> Vector2:
	return size * 0.5 + (screen_point - size * 0.5 - _view_offset) / _view_zoom


func _apply_view_transform() -> void:
	for placed in placed_pieces:
		var placed_node: TriominoPiece = placed.node
		_finish_drop_animation(placed_node)
		_update_piece_transform(placed_node, _cell_center(placed.cell))
	if _candidate != null:
		_update_piece_transform(_ghost, _cell_center(_candidate))


func _update_piece_transform(piece: TriominoPiece, world_center: Vector2) -> void:
	piece.pivot_offset = TILE_BOX * 0.5
	piece.position = _world_to_screen(world_center) - TILE_BOX * 0.5
	piece.scale = Vector2(_view_zoom, _view_zoom)


func _finish_drop_animation(piece: TriominoPiece) -> void:
	var piece_instance_id := piece.get_instance_id()
	if not _drop_tweens.has(piece_instance_id):
		return
	var drop_tween: Tween = _drop_tweens[piece_instance_id]
	if drop_tween != null and drop_tween.is_valid():
		drop_tween.kill()
	_drop_tweens.erase(piece_instance_id)
	piece.rotation_degrees = 0.0
	piece.modulate.a = 1.0
