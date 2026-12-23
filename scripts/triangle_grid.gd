class_name TriominoGrid
extends RefCounted

## Placed tiles on an integer triangle lattice. No pixels, no nodes.
##
## A cell is Vector3i(column, row, kind): kind 0 points up, kind 1 points down.
## A tile's numbers are always listed counter-clockwise from its apex:
##   up:   top, bottom-left, bottom-right
##   down: bottom, top-right, top-left   (the same tile turned 180 degrees)

const UP := 0
const DOWN := 1
const ORIGIN := Vector3i.ZERO
const TILES_AROUND_VERTEX := 6

## cell -> Array[int] of the three numbers
var tiles: Dictionary = {}
var _vertex_numbers: Dictionary = {}
var _vertex_tile_counts: Dictionary = {}
## Empty cells that share an edge with a placed tile (used as a set).
var _open_cells: Dictionary = {}


static func corners_of(cell: Vector3i) -> Array[Vector2i]:
	var column := cell.x
	var row := cell.y
	if cell.z == UP:
		return [Vector2i(column + 1, row - 1), Vector2i(column, row), Vector2i(column + 1, row)]
	return [Vector2i(column, row + 1), Vector2i(column + 1, row), Vector2i(column, row)]


## Neighbour N lies across the edge between corner N and corner N + 1.
static func neighbors_of(cell: Vector3i) -> Array[Vector3i]:
	var column := cell.x
	var row := cell.y
	if cell.z == UP:
		return [
			Vector3i(column, row - 1, DOWN),
			Vector3i(column, row, DOWN),
			Vector3i(column + 1, row - 1, DOWN),
		]
	return [
		Vector3i(column, row + 1, UP),
		Vector3i(column, row, UP),
		Vector3i(column - 1, row + 1, UP),
	]


## Centre of a cell relative to the centre of ORIGIN, for drawing only.
static func center_of(cell: Vector3i, side: float) -> Vector2:
	return _raw_center(cell, side) - _raw_center(ORIGIN, side)


static func rotation_degrees_of(cell: Vector3i) -> float:
	return 0.0 if cell.z == UP else 180.0


static func _raw_center(cell: Vector3i, side: float) -> Vector2:
	var total := Vector2.ZERO
	for vertex in corners_of(cell):
		total += Vector2(vertex.x + vertex.y * 0.5, vertex.y * sqrt(3.0) * 0.5)
	return total * side / 3.0


static func rotate_numbers(numbers: Array[int]) -> Array[int]:
	return [numbers[1], numbers[2], numbers[0]]


func clear() -> void:
	tiles.clear()
	_vertex_numbers.clear()
	_vertex_tile_counts.clear()
	_open_cells.clear()


func copy() -> TriominoGrid:
	var result := TriominoGrid.new()
	result.tiles = tiles.duplicate()
	result._vertex_numbers = _vertex_numbers.duplicate()
	result._vertex_tile_counts = _vertex_tile_counts.duplicate()
	result._open_cells = _open_cells.duplicate()
	return result


func is_empty() -> bool:
	return tiles.is_empty()


## Cells where a tile could go next, ignoring its numbers.
func open_cells() -> Array:
	return [ORIGIN] if tiles.is_empty() else _open_cells.keys()


func is_open(cell: Vector3i) -> bool:
	return cell == ORIGIN if tiles.is_empty() else _open_cells.has(cell)


func is_legal(cell: Vector3i, numbers: Array[int]) -> bool:
	if numbers.size() != 3 or not is_open(cell):
		return false
	var corners := corners_of(cell)
	for index in 3:
		if _vertex_numbers.get(corners[index], numbers[index]) != numbers[index]:
			return false
	return true


func can_fit_anywhere(numbers: Array[int]) -> bool:
	if numbers.size() != 3:
		return false
	var rotated := numbers
	for turn in 3:
		for cell in open_cells():
			if is_legal(cell, rotated):
				return true
		rotated = rotate_numbers(rotated)
	return false


## Every cell where the tile fits -> its numbers, turned to fit there. Prefers the
## numbers as given. Only a tile with three equal numbers fits a cell two ways.
func fitting_cells(numbers: Array[int]) -> Dictionary:
	var result: Dictionary = {}
	var rotated := numbers
	for turn in 3:
		for cell in open_cells():
			if not result.has(cell) and is_legal(cell, rotated):
				result[cell] = rotated
		rotated = rotate_numbers(rotated)
	return result


## Shapes completed by a tile in this empty cell. They depend only on the
## surrounding tiles, never on the numbers.
func features_at(cell: Vector3i) -> Dictionary:
	var shared_edges := 0
	var shared_edge_index := -1
	var neighbors := neighbors_of(cell)
	for index in 3:
		if tiles.has(neighbors[index]):
			shared_edges += 1
			shared_edge_index = index
	var corners := corners_of(cell)
	var hexagons := 0
	for corner in corners:
		if int(_vertex_tile_counts.get(corner, 0)) == TILES_AROUND_VERTEX - 1:
			hexagons += 1
	# Bridge: exactly one side matched, the other two sides open, and the corner
	# opposite the matched side touching the layout.
	var bridge := false
	if shared_edges == 1:
		var opposite_corner := corners[(shared_edge_index + 2) % 3]
		bridge = int(_vertex_tile_counts.get(opposite_corner, 0)) > 0
	return {"hexagons": hexagons, "bridge": bridge}


## The number each corner of an empty cell must show, or -1 if it is free.
func required_numbers(cell: Vector3i) -> Array[int]:
	var required: Array[int] = []
	for corner in corners_of(cell):
		required.append(int(_vertex_numbers.get(corner, -1)))
	return required


func place(cell: Vector3i, numbers: Array[int]) -> void:
	tiles[cell] = numbers.duplicate()
	var corners := corners_of(cell)
	for index in 3:
		_vertex_numbers[corners[index]] = numbers[index]
		_vertex_tile_counts[corners[index]] = int(_vertex_tile_counts.get(corners[index], 0)) + 1
	_open_cells.erase(cell)
	for neighbor in neighbors_of(cell):
		if not tiles.has(neighbor):
			_open_cells[neighbor] = true
