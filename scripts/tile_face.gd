class_name TriominoTileFace
extends Control

## The artwork of one tile, drawn by assets/tile.gdshader around this node's
## origin. It has no behaviour; TriominoPiece decides how it should look.

## Size of the drawn square in tile sides, leaving room for the glow.
const QUAD_SIZE := 1.44
const TileShader := preload("res://assets/tile.gdshader")

static var _blank_texture: ImageTexture

var side := 100.0:
	set(value):
		side = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader_material := ShaderMaterial.new()
	shader_material.shader = TileShader
	material = shader_material


func show_tile(numbers: Array[int], points_down: bool) -> void:
	material.set_shader_parameter("numbers", Vector3i(numbers[0], numbers[1], numbers[2]))
	material.set_shader_parameter("points_down", points_down)


func set_look(opacity: float, dim: float, tint: Color, glow: Color) -> void:
	material.set_shader_parameter("opacity", opacity)
	material.set_shader_parameter("dim", dim)
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("glow", glow)


func _draw() -> void:
	if _blank_texture == null:
		var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		_blank_texture = ImageTexture.create_from_image(image)
	var extent := side * QUAD_SIZE
	draw_texture_rect(_blank_texture, Rect2(Vector2(-extent, -extent) * 0.5, Vector2(extent, extent)), false)
