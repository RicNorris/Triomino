class_name TriominoMenus
extends Control

## Every screen that is not the board: home, match setup, friends, rules,
## settings, pause and results. Screens stack, so Back always returns to the
## one before.

## The tutorial opens on top of the menus, so it uses this too.
const LAYER := 100

signal solo_requested
signal resume_requested
## Without a server, on the same Wi-Fi.
signal host_requested
signal join_requested
signal quick_match_requested
signal online_table_requested
signal online_join_requested
signal rejoin_requested
signal waiting_action_requested
signal start_requested
signal leave_requested
signal tutorial_requested
signal continue_requested
## Back was pressed on the home screen.
signal quit_requested

const MAX_WIDTH := 460.0
const LEVEL_NAMES: Array[String] = ["Easy", "Medium", "Hard"]
const LENGTH_NAMES: Array[String] = ["One round", "First to 400"]

var settings: TriominoSettings
var name_edit := TriominoStyle.text_input("Your name", 24)
var address_edit := TriominoStyle.text_input("192.168.1.20", 45)
var lobby_code_edit := TriominoStyle.text_input("TRI-XXXX-XXXX-XXXXX", 40)
var room_code_edit := TriominoStyle.text_input("K7QMR", 12)
var solo_button: Button
var rejoin_button: Button
var waiting_button: Button
var resume_button: Button
var leave_note := TriominoStyle.label("You can't come back to it.", 17, TriominoStyle.CREAM, true)
var _replace_note := TriominoStyle.label("This replaces your unfinished match.", 15, TriominoStyle.LILAC, true)
var start_button: Button
var continue_button: Button
var results_home_button: Button
var winner_name_label := TriominoStyle.label("", 32, TriominoStyle.CREAM, true)
var win_summary_label := TriominoStyle.label("", 15, TriominoStyle.LILAC, true)
var results_rows := VBoxContainer.new()

var _stack: Array[String] = []
var _screens: Dictionary = {}
var _columns: Array[VBoxContainer] = []
var _status := TriominoStyle.label("", 15, TriominoStyle.SUN, true)
var _wifi_status := TriominoStyle.label("", 15, TriominoStyle.SUN, true)
var _waiting_label := TriominoStyle.label("", 22, TriominoStyle.CREAM, true)
var _waiting_cancel: Button
var _table_code := TriominoStyle.name_label("", 22, TriominoStyle.SUN)
var _table_status := TriominoStyle.label("", 15, TriominoStyle.LILAC, true)
var _table_players := VBoxContainer.new()
var _table_host_options := VBoxContainer.new()
var _code_box := VBoxContainer.new()
var _padding := TriominoStyle.margin(16, 12, 16, 16)
var _match_lengths: Array[TriominoChoice] = []


func _init(player_settings: TriominoSettings) -> void:
	settings = player_settings
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Above everything on the board, also a tile that is raised in the hand.
	z_index = LAYER
	var background := TriominoStyle.table_glow()
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(background)
	TriominoStyle.fill_screen(background, self)
	_padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_padding)
	_build_home()
	_build_solo()
	_build_friends()
	_build_wifi()
	_build_waiting()
	_build_table()
	_build_rules()
	_build_settings()
	_build_pause()
	_build_leave()
	_build_results()
	resized.connect(_fit_columns)
	go_home()


func open(screen: String) -> void:
	if current() != screen:
		_stack.append(screen)
	_show_current()


## Shows one screen with nothing behind it to go back to.
func open_only(screen: String) -> void:
	_stack = [screen]
	_show_current()


func go_home() -> void:
	open_only("home")


func close() -> void:
	_stack.clear()
	_show_current()


func current() -> String:
	return "" if _stack.is_empty() else _stack[-1]


func back() -> void:
	match current():
		"home":
			quit_requested.emit()
		"results":
			pass
		"table":
			leave_requested.emit()
		"waiting":
			if _waiting_cancel.visible:
				leave_requested.emit()
		_:
			_stack.pop_back()
			_show_current()


## Offers the match that was left unfinished.
func offer_resume(is_offered: bool) -> void:
	resume_button.visible = is_offered
	_replace_note.visible = is_offered


func offer_rejoin(is_offered: bool) -> void:
	rejoin_button.visible = is_offered


## One message in the middle, with something to press if there is a choice.
func show_waiting(text: String, action: String = "", can_cancel: bool = true) -> void:
	_waiting_label.text = text
	waiting_button.text = action
	waiting_button.visible = not action.is_empty()
	_waiting_cancel.visible = can_cancel
	open_only("waiting")


func show_status(message: String) -> void:
	_status.text = message
	_wifi_status.text = message
	for label in [_status, _wifi_status]:
		label.visible = not message.is_empty()
	_table_status.text = message


## Fills the waiting room. Each player is {"name", "wins", "host"}.
func show_table(players: Array[Dictionary], is_host: bool, code: String) -> void:
	_table_code.text = code
	_code_box.visible = not code.is_empty()
	_table_host_options.visible = is_host
	start_button.disabled = not is_host or players.size() < 2
	start_button.text = "Start match" if is_host else "Waiting for the host…"
	_clear(_table_players)
	for index in players.size():
		var player := players[index]
		var row := _player_row(index, player.name)
		if player.host:
			row.add_child(TriominoStyle.label("Host", 14, TriominoStyle.LILAC))
		if not player.get("connected", true):
			row.add_child(TriominoStyle.label("Away", 14, TriominoStyle.LILAC))
		if player.wins > 0:
			row.add_child(TriominoStyle.label(tr("%d won") % player.wins, 14, TriominoStyle.SUN))
		_table_players.add_child(_in_box(row))


## Fills the results. Each row is {"name", "score", "left", "winner", "index"}.
func show_results(title: String, summary: String, rows: Array[Dictionary]) -> void:
	winner_name_label.text = title
	win_summary_label.text = summary
	win_summary_label.visible = not summary.is_empty()
	_clear(results_rows)
	for row_data in rows:
		var row := _player_row(row_data.index, row_data.name)
		if row_data.left > 0:
			row.add_child(TriominoStyle.label(tr("%d in hand") % row_data.left, 13, TriominoStyle.LILAC))
		var score := TriominoStyle.label(str(row_data.score), 24, TriominoStyle.CREAM)
		score.name = "Score"
		row.add_child(score)
		results_rows.add_child(_in_box(row, row_data.winner))
	open_only("results")


func _show_current() -> void:
	visible = not _stack.is_empty()
	for screen_name in _screens:
		_screens[screen_name].visible = screen_name == current()
	_fit_columns()


func _fit_columns() -> void:
	var width := minf(size.x - 32.0, MAX_WIDTH)
	for column in _columns:
		column.custom_minimum_size.x = width


func _process(_delta: float) -> void:
	# Keeps the field being typed in above the on-screen keyboard.
	if not visible or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var covered := DisplayServer.virtual_keyboard_get_height() / get_window().content_scale_factor
	_padding.add_theme_constant_override("margin_bottom", 16 + int(covered))


# --- Building -----------------------------------------------------------------


## A scrolling, centred column. Returns the column to fill.
func _screen(screen_name: String, title: String = "", has_back: bool = true) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	_padding.add_child(page)
	_screens[screen_name] = page
	if not title.is_empty():
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 12)
		page.add_child(header)
		if has_back:
			var back_button := TriominoStyle.quiet_button("‹")
			back_button.add_theme_font_size_override("font_size", 28)
			back_button.pressed.connect(back)
			header.add_child(back_button)
		header.add_child(TriominoStyle.label(title, 25, TriominoStyle.CREAM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	page.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	center.add_child(column)
	_columns.append(column)
	return column


func _build_home() -> void:
	var column := _screen("home")
	column.add_child(_logo())
	var title := TriominoStyle.label(ProjectSettings.get_setting("application/config/name"), 44, TriominoStyle.CREAM)
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	column.add_child(_gap(10))
	resume_button = _button(column, "Continue match", TriominoStyle.PLAYER_COLORS[3], resume_requested.emit)
	rejoin_button = _button(column, "Back to your table", TriominoStyle.PLAYER_COLORS[3], rejoin_requested.emit)
	_button(column, "Quick match", TriominoStyle.VIOLET, quick_match_requested.emit)
	_button(column, "Play the computer", TriominoStyle.SUN, open.bind("solo"))
	_button(column, "Play with friends", TriominoStyle.MINT, open.bind("friends"))
	var learn_button := _button(column, "Learn to play", TriominoStyle.CORAL, tutorial_requested.emit)
	if not settings.tutorial_done:
		# New players see the lesson first.
		column.move_child(learn_button, learn_button.get_index() - 3)
	var small_row := HBoxContainer.new()
	small_row.add_theme_constant_override("separation", 12)
	column.add_child(small_row)
	for entry in [["Rules", "rules"], ["Settings", "settings"]]:
		var button := TriominoStyle.quiet_button(entry[0])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_let_scroll(button)
		button.pressed.connect(open.bind(entry[1]))
		small_row.add_child(button)


func _build_solo() -> void:
	var column := _screen("solo", "Play the computer")
	_choice(column, "Opponents", ["1", "2", "3"], "opponents")
	_choice(column, "Difficulty", LEVEL_NAMES, "level")
	_match_lengths.append(_choice(column, "Match", LENGTH_NAMES, "match_length"))
	column.add_child(_gap(6))
	column.add_child(_replace_note)
	solo_button = _button(column, "Start", TriominoStyle.SUN, solo_requested.emit)


func _build_friends() -> void:
	var column := _screen("friends", "Play with friends")
	_status.visible = false
	column.add_child(_status)
	_heading(column, "Your name")
	name_edit.text = settings.player_name
	name_edit.text_changed.connect(func(text: String) -> void: settings.change("player_name", text))
	column.add_child(name_edit)
	column.add_child(_gap(4))
	_heading(column, "Start a table")
	_button(column, "Create a table", TriominoStyle.SUN, online_table_requested.emit)
	column.add_child(_gap(4))
	_heading(column, "Or join one")
	column.add_child(room_code_edit)
	_button(column, "Join with this code", TriominoStyle.MINT, online_join_requested.emit)
	column.add_child(_gap(4))
	var wifi_button := TriominoStyle.quiet_button("No internet? Use the same Wi-Fi")
	_let_scroll(wifi_button)
	wifi_button.pressed.connect(open.bind("wifi"))
	column.add_child(wifi_button)


## A table kept by one of the players instead of the server.
func _build_wifi() -> void:
	var column := _screen("wifi", "Same Wi-Fi")
	_wifi_status.visible = false
	column.add_child(_wifi_status)
	column.add_child(TriominoStyle.label(
		"Everyone must be on the same Wi-Fi. If the player who creates the table leaves, the match ends.",
		15, TriominoStyle.CREAM, true
	))
	_button(column, "Create a table", TriominoStyle.SUN, host_requested.emit)
	column.add_child(_gap(4))
	_heading(column, "Or join one")
	column.add_child(lobby_code_edit)
	_button(column, "Join with this code", TriominoStyle.MINT, join_requested.emit)
	var details := VBoxContainer.new()
	details.visible = false
	var toggle := TriominoStyle.quiet_button("Connection details")
	_let_scroll(toggle)
	toggle.pressed.connect(func() -> void: details.visible = not details.visible)
	column.add_child(toggle)
	details.add_child(TriominoStyle.label(
		"The address of this device, which friends connect to.",
		14, TriominoStyle.LILAC, true
	))
	details.add_child(address_edit)
	column.add_child(details)


func _build_waiting() -> void:
	var column := _screen("waiting")
	_waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_waiting_label)
	column.add_child(_gap(6))
	waiting_button = _button(column, "", TriominoStyle.SUN, waiting_action_requested.emit)
	_waiting_cancel = TriominoStyle.quiet_button("Cancel")
	_let_scroll(_waiting_cancel)
	_waiting_cancel.pressed.connect(leave_requested.emit)
	column.add_child(_waiting_cancel)


func _build_table() -> void:
	var column := _screen("table", "Your table")
	_heading(_code_box, "Share this code")
	_table_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_box.add_child(_in_box(_table_code))
	_button(_code_box, "Copy code", TriominoStyle.MINT, func() -> void:
		DisplayServer.clipboard_set(_table_code.text)
		show_status(tr("Code copied."))
	)
	_code_box.add_theme_constant_override("separation", 10)
	column.add_child(_code_box)
	column.add_child(_table_status)
	_heading(column, "Players")
	_table_players.add_theme_constant_override("separation", 6)
	column.add_child(_table_players)
	_match_lengths.append(_choice(_table_host_options, "Match", LENGTH_NAMES, "match_length"))
	column.add_child(_table_host_options)
	start_button = _button(column, "Start match", TriominoStyle.SUN, start_requested.emit)


func _build_rules() -> void:
	var column := _screen("rules", "Rules")
	for section in [
		["The goal", "Score the most points. Each tile you place scores the sum of its three numbers."],
		["Placing a tile", "A tile must share a full side with a tile on the table, and every corner that touches must show the same number."],
		["Drawing", "If nothing fits, draw a tile. Each draw costs 5 points. After three draws with no luck you lose 10 more and your turn ends."],
		["Bridge: +40", "Match one side, and touch another tile with the opposite corner."],
		["Hexagon: +50", "Place the sixth tile that closes a full circle. Closing two at once scores 60, and three scores 70."],
		["Going out: +25", "Play your last tile first and you also score the numbers left in everyone else's hands."],
		["Blocked", "If nobody can move and no tiles are left to draw, everyone loses the numbers left in their own hand."],
		["Who starts", "Everyone draws one tile. The highest one starts."],
		["First to 400", "Keep playing rounds until someone reaches 400. The highest score then wins."],
	]:
		_heading(column, section[0])
		column.add_child(TriominoStyle.label(section[1], 16, TriominoStyle.CREAM, true))
	column.add_child(_gap(4))
	_button(column, "Learn by playing", TriominoStyle.CORAL, tutorial_requested.emit)


func _build_settings() -> void:
	var column := _screen("settings", "Settings")
	_heading(column, "Language")
	var languages := TriominoChoice.new(["English", "Português"], 1 if settings.language == "pt" else 0)
	languages.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	languages.chosen.connect(func(index: int) -> void: settings.change("language", ["en", "pt"][index]))
	_let_scroll(languages)
	column.add_child(languages)
	_on_off(column, "Sound", "sound")
	if OS.has_feature("mobile"):
		_on_off(column, "Vibration", "vibration")
	else:
		_heading(column, "Screen")
		var fullscreen_button := TriominoStyle.quiet_button("Fullscreen on or off (F11)")
		fullscreen_button.pressed.connect(toggle_fullscreen)
		_let_scroll(fullscreen_button)
		column.add_child(fullscreen_button)
	var privacy_url: String = ProjectSettings.get_setting("triomino/privacy_url", "")
	if not privacy_url.is_empty():
		var privacy_button := TriominoStyle.quiet_button("Privacy policy")
		privacy_button.pressed.connect(func() -> void: OS.shell_open(privacy_url))
		_let_scroll(privacy_button)
		column.add_child(privacy_button)
	if OS.is_debug_build():
		# Only for trying the game against a test server.
		var server_label := TriominoStyle.label("Test server", 17, TriominoStyle.SUN)
		server_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		column.add_child(server_label)
		var server_edit := TriominoStyle.text_input("ws://192.168.1.20:28746", 80)
		server_edit.text = settings.server_url
		server_edit.text_changed.connect(func(text: String) -> void:
			settings.change("server_url", text.strip_edges())
		)
		column.add_child(server_edit)


func _build_pause() -> void:
	var column := _screen("pause", "Paused", false)
	_button(column, "Keep playing", TriominoStyle.SUN, close)
	for entry in [["Rules", "rules"], ["Settings", "settings"], ["Leave match", "leave"]]:
		var button := TriominoStyle.quiet_button(entry[0])
		_let_scroll(button)
		button.pressed.connect(open.bind(entry[1]))
		column.add_child(button)


func _build_leave() -> void:
	var column := _screen("leave", "Leave match?", false)
	column.add_child(leave_note)
	_button(column, "Keep playing", TriominoStyle.SUN, close)
	_button(column, "Leave", TriominoStyle.CORAL, leave_requested.emit)


func _build_results() -> void:
	var column := _screen("results")
	winner_name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	win_summary_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	for text_label in [winner_name_label, win_summary_label]:
		text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(text_label)
	results_rows.add_theme_constant_override("separation", 6)
	column.add_child(results_rows)
	column.add_child(_gap(6))
	continue_button = _button(column, "Continue", TriominoStyle.SUN, continue_requested.emit)
	results_home_button = TriominoStyle.quiet_button("Leave")
	_let_scroll(results_home_button)
	results_home_button.pressed.connect(leave_requested.emit)
	column.add_child(results_home_button)


func _logo() -> Control:
	var logo := Control.new()
	logo.custom_minimum_size.y = 112
	var side := 92.0
	for entry in [[Vector3i(0, 0, 0), [5, 3, 1]], [Vector3i(1, -1, 1), [1, 2, 5]], [Vector3i(1, 0, 0), [2, 1, 4]]]:
		var face := TriominoTileFace.new()
		face.side = side
		var numbers: Array[int] = []
		numbers.assign(entry[1])
		var cell: Vector3i = entry[0]
		face.show_tile(numbers, cell.z == TriominoGrid.DOWN)
		face.set_look(1.0, 0.0, TriominoPiece.NO_TINT, Color(1, 1, 1, 0))
		face.set_meta("offset", TriominoGrid.center_of(cell, side))
		logo.add_child(face)
	logo.resized.connect(func() -> void:
		for face in logo.get_children():
			face.position = Vector2(logo.size.x * 0.5 - side * 0.5, 62.0) + face.get_meta("offset")
	)
	return logo


func _button(parent: Node, text: String, color: Color, action: Callable) -> Button:
	var button := TriominoStyle.chunky_button(text, color)
	_let_scroll(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _heading(parent: Node, text: String) -> void:
	parent.add_child(TriominoStyle.label(text, 17, TriominoStyle.SUN))


func _choice(parent: Node, title: String, options: Array, key: String) -> TriominoChoice:
	_heading(parent, title)
	var choice := TriominoChoice.new(options, settings.get(key))
	choice.chosen.connect(func(index: int) -> void:
		settings.change(key, index)
		if key == "match_length":
			for other in _match_lengths:
				other.select(index)
	)
	_let_scroll(choice)
	parent.add_child(choice)
	return choice


func _on_off(parent: Node, title: String, key: String) -> void:
	_heading(parent, title)
	var choice := TriominoChoice.new(["On", "Off"], 0 if settings.get(key) else 1)
	choice.chosen.connect(func(index: int) -> void: settings.change(key, index == 0))
	_let_scroll(choice)
	parent.add_child(choice)


## Lets a finger that starts on a button still scroll the page.
func _let_scroll(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_PASS
	for child in control.get_children():
		if child is Control:
			_let_scroll(child)


func _player_row(index: int, player_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(TriominoStyle.tile_icon(TriominoStyle.player_color(index), 20.0))
	row.add_child(TriominoStyle.name_label(player_name, 17, TriominoStyle.CREAM))
	return row


func _in_box(content: Control, is_winner: bool = false) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := TriominoStyle.box(TriominoStyle.SHADE, 14, 12)
	style.border_color = TriominoStyle.SUN
	style.set_border_width_all(3 if is_winner else 0)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_child(content)
	return panel


func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func toggle_fullscreen() -> void:
	var is_fullscreen := DisplayServer.window_get_mode() in [
		DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
	]
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_MAXIMIZED if is_fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN
	)
