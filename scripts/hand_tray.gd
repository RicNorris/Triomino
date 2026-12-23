class_name TriominoHandTray
extends Container

## Lays out the player's tiles in as many rows as make them largest, so a full
## hand stays visible and easy to touch without scrolling.

const MAX_TILE_WIDTH := 112.0
const MAX_ROWS := 4
const GAP := 6.0
# Height of a triangle, and its side, as shares of its box.
const TILE_ASPECT := 0.92
const TILE_SIDE_RATIO := 0.96


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_arrange()


func visible_tiles() -> Array[TriominoPiece]:
	var tiles: Array[TriominoPiece] = []
	for child in get_children():
		if child is TriominoPiece and child.visible:
			tiles.append(child)
	return tiles


func _arrange() -> void:
	var tiles := visible_tiles()
	if tiles.is_empty():
		return
	var columns := tiles.size()
	var tile_width := 0.0
	for rows in range(1, MAX_ROWS + 1):
		var row_columns := ceili(float(tiles.size()) / rows)
		var width := minf(
			(size.x - GAP * (row_columns - 1)) / row_columns,
			(size.y - GAP * (rows - 1)) / rows / TILE_ASPECT
		)
		if width > tile_width:
			tile_width = width
			columns = row_columns
	tile_width = minf(tile_width, MAX_TILE_WIDTH)
	var box := Vector2(tile_width, tile_width * TILE_ASPECT)
	var row_count := ceili(float(tiles.size()) / columns)
	var top := (size.y - row_count * box.y - (row_count - 1) * GAP) * 0.5
	for index in tiles.size():
		var row := index / columns
		var in_row := mini(columns, tiles.size() - row * columns)
		var left := (size.x - in_row * box.x - (in_row - 1) * GAP) * 0.5
		tiles[index].fit_box(
			Rect2(Vector2(left + (index % columns) * (box.x + GAP), top + row * (box.y + GAP)), box),
			tile_width * TILE_SIDE_RATIO
		)
