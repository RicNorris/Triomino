class_name TriominoSettings
extends RefCounted

## The player's own choices, kept on the device between sessions.

signal changed

const PATH := "user://settings.cfg"
const SECTION := "player"

var player_name := ""
## "en" or "pt". Starts as the device's language.
var language := "en"
var sound := true
var vibration := true
var tutorial_done := false
## Last used choices, as positions in their lists on screen.
var opponents := 0
var level := 0
var match_length := 0
## Where the online server is. Players never see this; test builds can change it.
var server_url := _normal_server()

var _is_saved := true


func _init() -> void:
	# Tests replace the main loop. They must not read or change the player's file.
	_is_saved = Engine.get_main_loop().get_script() == null
	if not _is_saved:
		return
	language = "pt" if OS.get_locale_language() == "pt" else "en"
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	for key in _keys():
		if key == "server_url" and not OS.is_debug_build():
			continue
		var value: Variant = file.get_value(SECTION, key, get(key))
		if typeof(value) == typeof(get(key)):
			set(key, value)


## Changes one setting by name and remembers it.
func change(key: String, value: Variant) -> void:
	if get(key) == value:
		return
	set(key, value)
	if _is_saved:
		var file := ConfigFile.new()
		for saved_key in _keys():
			# The normal server is not a choice, so a new version may move it.
			if saved_key == "server_url" and server_url == _normal_server():
				continue
			file.set_value(SECTION, saved_key, get(saved_key))
		file.save(PATH)
	changed.emit()


static func _normal_server() -> String:
	return ProjectSettings.get_setting("triomino/online/server_url", "")


func _keys() -> Array[String]:
	return [
		"player_name", "language", "sound", "vibration", "tutorial_done",
		"opponents", "level", "match_length", "server_url",
	]
