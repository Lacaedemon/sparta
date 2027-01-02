class_name GroundPaint
## The photographs, which paint each kind of ground gets, and the maps that tell PhotoGround's shader where each lies.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## The photographs, by the name of the shader parameter each fills.
const PHOTOS := {
	"grass": "res://assets/ground/grass_ground.jpg",
	"turf": "res://assets/ground/forrest_ground_01.jpg",
	"wood": "res://assets/ground/forrest_ground_03.jpg",
	"rock": "res://assets/ground/aerial_rocks_02.jpg",
	"mud": "res://assets/ground/brown_mud_03.jpg",
	"sand": "res://assets/ground/sand_01.jpg",
	"stones": "res://assets/ground/river_small_rocks.jpg",
}
## The paint each ground type of data/ground_types.json gets. One that is not here shows as grass:
## open ground, and a boulder field, which its boulders mark (StandingArt).
const PAINT := {
	"woods": "wood", "heavy_brush": "wood", "light_brush": "brush", "swampy_bog": "mud",
	"loose_sand": "sand", "dirt_road": "stones",
}
## Where each paint is kept in the two maps the shader reads: [map, colour channel].
const CHANNELS := {
	"wood": [0, 0], "rock": [0, 1], "mud": [0, 2], "sand": [0, 3], "brush": [1, 2], "stones": [1, 3],
}
const DEEPEST: float = 2.0 * WorldScaleRef.WU_PER_M   # the depth that counts as 1 in the water map
const MAP_TEXELS := 0.25   # of the maps, to a world unit


## The paint a terrain patch gets, "" for plain grass.
static func paint_of(patch: Dictionary) -> String:
	var ground_type: Dictionary = GroundTypes.for_patch(patch)
	return "rock" if ground_type.is_empty() else PAINT.get(ground_type["id"], "")


## The maps the shader reads, each MAP_TEXELS to a world unit: which ground lies where (wood, rock,
## mud, sand), and the rivers with the other two (river, its depth, brush, stones).
static func maps(ground: Rect2, terrain: Array, rivers: Array[River]) -> Array[Image]:
	var size := Vector2i((ground.size * MAP_TEXELS).ceil()).max(Vector2i(2, 2))
	var out: Array[Image] = [Image.create(size.x, size.y, false, Image.FORMAT_RGBA8),
			Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)]
	for patch in terrain:
		var from := Vector2i(((patch["rect"].position - ground.position) * MAP_TEXELS).round())
		var to := Vector2i(((patch["rect"].end - ground.position) * MAP_TEXELS).round())
		var on := Rect2i(from, (to - from).max(Vector2i.ONE))   # the narrowest track still shows
		for map in out:
			map.fill_rect(on, Color(0, 0, 0, 0))   # the later of two patches wins, as in GroundField
		var paint: String = paint_of(patch)
		if paint != "":
			var colour := Color(0, 0, 0, 0)
			colour[CHANNELS[paint][1]] = 1.0
			out[CHANNELS[paint][0]].fill_rect(on, colour)
	for river in rivers:
		_lay_river(out[1], river, ground)
	return out


static func _lay_river(map: Image, river: River, ground: Rect2) -> void:
	var from := Vector2i(((river.rect.position - ground.position) * MAP_TEXELS).floor()).max(Vector2i.ZERO)
	var to := Vector2i(((river.rect.end - ground.position) * MAP_TEXELS).ceil()).min(map.get_size())
	for y in range(from.y, to.y):
		for x in range(from.x, to.x):
			var pos: Vector2 = ground.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / MAP_TEXELS
			if river.rect.has_point(pos):
				var was: Color = map.get_pixel(x, y)
				var depth: float = clampf(river.depth_at(pos) / DEEPEST, 0.0, 1.0)
				map.set_pixel(x, y, Color(1.0, maxf(was.g, depth), was.b, was.a))


## Slow, seamless noise, by which the shader varies the grass and roughens the edges.
static func noise() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = TerrainArt.ART_SEED
	n.frequency = 0.012
	n.fractal_octaves = 4
	var img := n.get_seamless_image(256, 256)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
