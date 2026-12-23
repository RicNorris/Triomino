class_name TriominoStyle
extends RefCounted

## Colours and widgets shared by every screen.

const INK := Color("#34294f")
const CREAM := Color("#fff8df")
const LILAC := Color("#d9d3ff")
const SUN := Color("#ffd34e")
const MINT := Color("#67d5c0")
const CORAL := Color("#ff8c8c")
const VIOLET := Color("#c9a7ff")
const RED := Color("#ff7a86")
const TABLE_CENTER := Color("#5a4db0")
const TABLE_EDGE := Color("#2c2461")
const SHADE := Color(0.12, 0.09, 0.28, 0.72)
const PLAYER_COLORS: Array[Color] = [SUN, MINT, CORAL, Color("#8eb8ff")]
# Android's recommended smallest touch target.
const TOUCH_SIZE := 48.0


static func player_color(index: int) -> Color:
	return PLAYER_COLORS[index % PLAYER_COLORS.size()]


static func rounder_font() -> Font:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 0.7
	return font


## Keeps a background behind the camera notch while its owner stays clear of it.
static func fill_screen(background: Control, owner: Control) -> void:
	background.set_anchors_preset(Control.PRESET_TOP_LEFT)
	owner.item_rect_changed.connect(func() -> void:
		background.global_position = Vector2.ZERO
		background.size = owner.get_viewport_rect().size
	)


static func table_glow() -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, TABLE_CENTER)
	gradient.set_color(1, TABLE_EDGE)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.45)
	texture.fill_to = Vector2(1.15, 0.45)
	texture.width = 512
	texture.height = 512
	var glow := TextureRect.new()
	glow.texture = texture
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return glow


static func label(copy: String, font_size: int, color: Color, wraps: bool = false) -> Label:
	var result := Label.new()
	result.text = copy
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	if wraps:
		result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result


## A label for something a player typed, which must never be translated.
static func name_label(copy: String, font_size: int, color: Color) -> Label:
	var result := label(copy, font_size, color)
	result.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	result.clip_text = true
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return result


static func margin(left: int, top: int, right: int, bottom: int) -> MarginContainer:
	var result := MarginContainer.new()
	result.add_theme_constant_override("margin_left", left)
	result.add_theme_constant_override("margin_top", top)
	result.add_theme_constant_override("margin_right", right)
	result.add_theme_constant_override("margin_bottom", bottom)
	return result


static func box(background: Color, radius: int, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(padding)
	return style


## A big cartoon button with a thick lower lip, moulded like the tiles.
static func chunky_button(text: String, color: Color, height: float = 60.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = height
	button.add_theme_font_size_override("font_size", 18 if height >= 56.0 else 16)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color_name, INK)
	button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	var looks := {
		"normal": [color, 7], "hover": [color.lightened(0.18), 7], "pressed": [color, 2],
		"disabled": [Color(1, 1, 1, 0.08), 0],
	}
	for style_name in looks:
		var style := box(looks[style_name][0], 20, 8)
		style.border_color = color.darkened(0.35)
		style.border_width_bottom = looks[style_name][1]
		button.add_theme_stylebox_override(style_name, style)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


static func quiet_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(TOUCH_SIZE, TOUCH_SIZE)
	button.add_theme_font_size_override("font_size", 16)
	for color_name in ["font_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color_name, LILAC)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	for style_name in ["normal", "pressed", "focus"]:
		button.add_theme_stylebox_override(style_name, box(Color(SHADE, 0.55), 16, 8))
	button.add_theme_stylebox_override("hover", box(Color(SHADE, 0.9), 16, 8))
	return button


static func style_choice(button: Button) -> void:
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", LILAC)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	for color_name in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(color_name, INK)
	button.add_theme_color_override("font_focus_color", LILAC)
	button.add_theme_stylebox_override("normal", box(SHADE, 14, 8))
	button.add_theme_stylebox_override("hover", box(Color(SHADE, 0.95), 14, 8))
	for style_name in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(style_name, box(SUN, 14, 8))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


static func text_input(placeholder: String, max_length: int) -> LineEdit:
	var input := LineEdit.new()
	input.placeholder_text = placeholder
	input.max_length = max_length
	input.custom_minimum_size.y = TOUCH_SIZE
	input.add_theme_font_size_override("font_size", 17)
	input.add_theme_color_override("font_color", INK)
	input.add_theme_color_override("font_uneditable_color", INK)
	input.add_theme_color_override("font_placeholder_color", Color("#8f7886"))
	input.add_theme_color_override("caret_color", TABLE_CENTER)
	for style_name in ["normal", "read_only"]:
		input.add_theme_stylebox_override(style_name, box(CREAM, 14, 12))
	var focus := box(CREAM, 14, 12)
	focus.border_color = SUN
	focus.set_border_width_all(3)
	focus.set_expand_margin_all(2)
	input.add_theme_stylebox_override("focus", focus)
	return input


## A small triangle, used next to the number of tiles a player holds.
static func tile_icon(color: Color, width: float = 12.0) -> Control:
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(width, width * 0.87)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(func() -> void:
		icon.draw_colored_polygon(
			[Vector2(width * 0.5, 0), Vector2(width, width * 0.87), Vector2(0, width * 0.87)], color
		)
	)
	return icon


static func punch(control: Control) -> void:
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2(1.15, 1.15)
	var tween := control.create_tween()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "scale", Vector2.ONE, 0.32)
