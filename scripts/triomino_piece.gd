class_name TriominoPiece
extends Control

signal selected(piece: TriominoPiece)
## The player tapped a tile that was already selected.
signal turn_requested
## While dragging: where the middle of the tile should be drawn.
signal dragged(global_point: Vector2)
signal dropped

const NO_TINT := Color(1, 1, 1, 0)
const SELECTED_GLOW := Color("#ffd94a")
const UNPLAYABLE_DIM := 0.55
const DRAG_START := 14.0
const FINGER_LIFT := 64.0

var piece_id := -1
var numbers: Array[int] = [0, 0, 0]
var side_length := 108.0
var orientation_degrees := 0.0
var tint := NO_TINT
var is_selected := false
var is_available := true
var preview_alpha := 1.0:
	set(value):
		preview_alpha = value
		_refresh_face()
var interactive := true
var playability_indicator_visible := false
var can_play_anywhere := false
var _hovered := false
var _is_held := false
var _is_dragging := false
var _was_selected := false
var _press_position := Vector2.ZERO
var _motion_tween: Tween
var _face := TriominoTileFace.new()


func _init() -> void:
	add_child(_face)


func _ready() -> void:
	pivot_offset = size * 0.5
	resized.connect(_update_pivot)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if interactive else Control.CURSOR_ARROW
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	_refresh_face()


func configure(
	new_id: int,
	new_numbers: Array[int],
	new_side_length: float = 108.0,
	new_orientation: float = 0.0,
	new_tint: Color = NO_TINT
) -> void:
	piece_id = new_id
	numbers = new_numbers.duplicate()
	side_length = new_side_length
	orientation_degrees = new_orientation
	tint = new_tint
	playability_indicator_visible = false
	can_play_anywhere = false
	_refresh_face()


func set_selected(value: bool) -> void:
	is_selected = value
	_update_layer()
	_animate_pose(Vector2(1.075, 1.075) if value else Vector2.ONE, -2.0 if value else 0.0)
	_refresh_face()


func set_available(value: bool) -> void:
	is_available = value
	mouse_filter = Control.MOUSE_FILTER_STOP if value and interactive else Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if value and interactive else Control.CURSOR_ARROW
	_refresh_face()


## Fills a box in the hand.
func fit_box(box: Rect2, new_side_length: float) -> void:
	side_length = new_side_length
	position = box.position
	size = box.size
	_refresh_face()


func set_playability_indicator(show_indicator: bool, playable: bool) -> void:
	if playability_indicator_visible == show_indicator and can_play_anywhere == playable:
		return
	playability_indicator_visible = show_indicator
	can_play_anywhere = playable
	_refresh_face()


func rotate_numbers_clockwise() -> void:
	if numbers.size() != 3:
		return
	numbers = [numbers[1], numbers[2], numbers[0]]
	_refresh_face()


func _gui_input(event: InputEvent) -> void:
	if not interactive or not is_available:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press_position = get_global_transform() * event.position
			_was_selected = is_selected
			_is_held = true
			selected.emit(self)
		elif _is_held:
			_is_held = false
			if _is_dragging:
				_is_dragging = false
				dropped.emit()
			elif _was_selected and is_selected:
				turn_requested.emit()
		accept_event()
	elif event is InputEventMouseMotion and _is_held and is_selected:
		var point := get_global_transform() * (event as InputEventMouseMotion).position
		if not _is_dragging and point.distance_to(_press_position) > DRAG_START:
			_is_dragging = true
		if _is_dragging:
			# Keep the tile visible above a finger.
			var lift := FINGER_LIFT if event.device == InputEvent.DEVICE_ID_EMULATION else 0.0
			dragged.emit(point - Vector2(0.0, lift))
			accept_event()


func _refresh_face() -> void:
	_face.position = size * 0.5
	if interactive:
		# Triangles hang low around their centre; lift them into the box.
		_face.position.y += side_length / sqrt(3.0) * 0.25
	_face.side = side_length
	_face.show_tile(numbers, is_equal_approx(orientation_degrees, 180.0))
	var unplayable := playability_indicator_visible and not can_play_anywhere
	var glow := Color(SELECTED_GLOW, 1.0 if is_selected else 0.0)
	_face.set_look(preview_alpha, UNPLAYABLE_DIM if unplayable else 0.0, tint, glow)


static func get_triangle_vertices(center: Vector2, side: float, degrees: float) -> Array[Vector2]:
	var radius := side / sqrt(3.0)
	var rotation := deg_to_rad(degrees)
	var vertices: Array[Vector2] = []
	for base_degrees in [-90.0, 150.0, 30.0]:
		var angle := deg_to_rad(base_degrees) + rotation
		vertices.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return vertices


func _on_mouse_entered() -> void:
	# A finger never hovers, so the pose would stay after a tap.
	if OS.has_feature("mobile"):
		return
	_hovered = true
	_update_layer()
	var tilt := -2.5 if piece_id % 2 == 0 else 2.5
	_animate_pose(Vector2(1.09, 1.09), tilt)


func _on_mouse_exited() -> void:
	_hovered = false
	_update_layer()
	_animate_pose(Vector2(1.075, 1.075) if is_selected else Vector2.ONE, -2.0 if is_selected else 0.0)


## A raised tile overlaps its neighbours.
func _update_layer() -> void:
	z_index = 20 if _hovered else (10 if is_selected else 0)


func _update_pivot() -> void:
	pivot_offset = size * 0.5
	_refresh_face()


func _animate_pose(target_scale: Vector2, target_rotation: float) -> void:
	if not is_inside_tree() or not interactive:
		return
	if _motion_tween != null and _motion_tween.is_valid():
		_motion_tween.kill()
	_motion_tween = create_tween().set_parallel(true)
	_motion_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_motion_tween.tween_property(self, "scale", target_scale, 0.18)
	_motion_tween.tween_property(self, "rotation_degrees", target_rotation, 0.18)
