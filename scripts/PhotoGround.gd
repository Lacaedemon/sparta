class_name PhotoGround
extends Node2D
## The battlefield painted from photographs of ground (assets/ground), under everything Battle
## draws. Settings.photo_ground chooses between it and TerrainArt's plain colours. Render only: it
## reads the map, and nothing in the sim reads it.
##
## The shader (assets/shaders/photo_ground.gdshader) blends more than ten samples at each spot, and
## the ground never changes, so it is painted once onto a picture and only the picture is drawn. A
## field too large for a sharp picture keeps the shader.

const SHADER := "res://assets/shaders/photo_ground.gdshader"
## Texels to a world unit: of the finished picture, and the fewest that still look sharp close up.
## MAX_SIDE is the widest picture every graphics card of the last decade can hold.
const PICTURE_TEXELS := 2.0
const SHARP_TEXELS := 1.2
const MAX_SIDE := 4096

var _ground: Rect2
var _picture: Texture2D = null


## Paints `ground`, of which `field` is the part the armies may use, and lays it under `battle`.
static func under(battle: Node2D, field: Rect2, ground: Rect2, terrain: Array, rivers: Array[River]) -> PhotoGround:
	var g := PhotoGround.new()
	g._ground = ground
	g.show_behind_parent = true
	g.material = _paint(field, ground, terrain, rivers)
	battle.add_child(g)
	return g


static func _paint(field: Rect2, ground: Rect2, terrain: Array, rivers: Array[River]) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	for key in GroundPaint.PHOTOS:
		m.set_shader_parameter(key, load(GroundPaint.PHOTOS[key]))
	m.set_shader_parameter("slow_noise", GroundPaint.noise())
	m.set_shader_parameter("origin", ground.position)
	m.set_shader_parameter("extent", ground.size)
	m.set_shader_parameter("playable_from", field.position)
	m.set_shader_parameter("playable_to", field.end)
	var laid: Array[Image] = GroundPaint.maps(ground, terrain, rivers)
	m.set_shader_parameter("cover", ImageTexture.create_from_image(laid[0]))
	m.set_shader_parameter("water", ImageTexture.create_from_image(laid[1]))
	return m


## The size in texels of a picture of ground `size` world units wide and high, or zero where the
## largest picture would look blurred close up.
static func picture_size(size: Vector2) -> Vector2i:
	var texels: float = minf(PICTURE_TEXELS, MAX_SIDE / maxf(size.x, size.y))
	return Vector2i((size * texels).ceil()) if texels >= SHARP_TEXELS else Vector2i.ZERO


func _ready() -> void:
	var size: Vector2i = picture_size(_ground.size)
	if size != Vector2i.ZERO and DisplayServer.get_name() != "headless":
		_paint_once(size)


## Has the shader paint the ground onto a picture off screen, then draws that from there on. The
## picture is read back so that it can have mipmaps, without which it would shimmer from far off.
func _paint_once(size: Vector2i) -> void:
	var easel := SubViewport.new()
	easel.size = size
	easel.disable_3d = true
	easel.render_target_update_mode = SubViewport.UPDATE_ONCE
	var canvas := ColorRect.new()
	canvas.size = size
	canvas.material = material
	easel.add_child(canvas)
	add_child(easel)
	# A connection, not an await: one goes quietly when a battle is left before its ground is painted.
	RenderingServer.frame_post_draw.connect(_take_down.bind(easel), CONNECT_ONE_SHOT)


func _take_down(easel: SubViewport) -> void:
	_hang(easel.get_texture().get_image())
	easel.queue_free()


func _hang(img: Image) -> void:
	if img == null or img.is_empty():
		return
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	_picture = ImageTexture.create_from_image(img)
	material = null
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	queue_redraw()


func _draw() -> void:
	if _picture != null:
		draw_texture_rect(_picture, _ground, false)
	else:
		# A texture for its UVs alone. Not one the shader repeats: being drawn would stop the repeating.
		draw_texture_rect(material.get_shader_parameter("cover"), _ground, false)
