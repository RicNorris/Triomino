class_name TriominoSavedMatch
extends RefCounted

## The unfinished match against the computer, kept on the device so it survives
## the app being closed. Saved after every move.

const VERSION := 1

## Empty means nothing is ever saved.
var path := "user://match.dat"


func _init() -> void:
	# Tests replace the main loop. They must not read or change the player's file.
	if Engine.get_main_loop().get_script() != null:
		path = ""


func store(engine: TriominoMatchEngine, level: int) -> void:
	if path.is_empty():
		return
	# Written beside the old file first, so being closed halfway loses nothing.
	var new_path := path + ".new"
	var file := FileAccess.open(new_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_var({"version": VERSION, "level": level, "match": engine.save_data()})
	var is_written := file.get_error() == OK
	file.close()
	if is_written:
		DirAccess.rename_absolute(new_path, path)


func clear() -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func exists() -> bool:
	return restore(TriominoMatchEngine.new()) >= 0


## Continues the saved match in this engine and returns the computer's level, or
## -1 if there is no usable match.
func restore(engine: TriominoMatchEngine) -> int:
	if path.is_empty() or not FileAccess.file_exists(path):
		return -1
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 8:
		return -1
	var data: Variant = file.get_var()
	if not data is Dictionary or not data.get("version") is int or data.version != VERSION:
		return -1
	var level: Variant = data.get("level")
	if not level is int or level < 0 or level >= TriominoMenus.LEVEL_NAMES.size():
		return -1
	if not data.get("match") is Dictionary or not engine.load_data(data.match):
		return -1
	return level
