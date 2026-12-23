extends SceneTree

## Every text the player can see must have a Portuguese version with the same
## placeholders.

const MainScene := preload("res://scenes/main.tscn")

var _failures := 0
var _translation: Translation = load("res://assets/pt.po")
var _known: Dictionary = {}


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for message in _translation.get_message_list():
		_known[message] = true
		var translated := str(_translation.get_message(message))
		_expect(_placeholders(message) == _placeholders(translated), "Different placeholders: %s" % message)

	var in_code := RegEx.create_from_string("\\btr\\(\"((?:[^\"\\\\]|\\\\.)*)\"\\)")
	var refusals := RegEx.create_from_string("(?:_refuse\\((?:connection, )?|_fail\\(|failed\\.emit\\(|show_waiting\\(|\"error\": |reject_join_for\\(peer_id, )\"([^\"]+)\"")
	for file in DirAccess.get_files_at("res://scripts"):
		if file.ends_with(".gd"):
			var source := FileAccess.get_file_as_string("res://scripts/" + file)
			for pattern in [in_code, refusals]:
				for found in pattern.search_all(source):
					_expect(_known.has(found.get_string(1)), "%s is not translated: %s" % [file, found.get_string(1)])
	for animal in TriominoOnlineRoom.QUICK_NAMES:
		_expect(_known.has(animal), "%s is not translated" % animal)
	for step in TriominoTutorial.STEPS:
		for key in ["title", "text", "praise"]:
			_expect(_known.has(step[key]), "Tutorial text is not translated: %s" % step[key])

	var main: Variant = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	_check_controls(main.menus)
	main.settings.change("language", "pt")
	_expect(main.tr("Your turn!") == "É a tua vez!", "Changing the language should take effect at once")
	main.queue_free()
	TranslationServer.set_locale("en")
	if _failures == 0:
		print("Translation tests passed.")
		quit()
	else:
		quit(1)


func _check_controls(node: Node) -> void:
	if (node is Label or node is Button) and node.can_auto_translate():
		var has_letters: bool = node.text.to_lower() != node.text.to_upper()
		_expect(not has_letters or _known.has(node.text), "A menu text is not translated: %s" % node.text)
	for child in node.get_children():
		_check_controls(child)


func _placeholders(text: String) -> Array:
	return RegEx.create_from_string("%\\+?[ds]").search_all(text).map(func(found): return found.get_string())


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
