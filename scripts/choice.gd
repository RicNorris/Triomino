class_name TriominoChoice
extends HBoxContainer

## A row of big buttons where exactly one is chosen.

signal chosen(index: int)

var selected := 0
var _buttons: Array[Button] = []


func _init(options: Array, start: int = 0) -> void:
	add_theme_constant_override("separation", 6)
	for index in options.size():
		var button := Button.new()
		button.text = options[index]
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_stretch_ratio = 1.0
		button.custom_minimum_size.y = 46
		TriominoStyle.style_choice(button)
		button.pressed.connect(func() -> void:
			select(index)
			chosen.emit(index)
		)
		add_child(button)
		_buttons.append(button)
	select(start)


func select(index: int) -> void:
	selected = clampi(index, 0, _buttons.size() - 1)
	for button_index in _buttons.size():
		_buttons[button_index].set_pressed_no_signal(button_index == selected)
