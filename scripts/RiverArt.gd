class_name RiverArt
extends RefCounted
## A river's picture, drawn under the men as TerrainArt's patches are and by the same rules: a
## fixed seed, and nothing here is read by the sim. Deep water is dark, so a ford shows as a pale band, and the
## faster the water runs the whiter its ripples.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const BANK := Color(0.45, 0.38, 0.24)
const SHALLOW := Color(0.50, 0.62, 0.58)
const DEEP := Color(0.10, 0.24, 0.36)
const DARKEST: float = 2.0 * WorldScaleRef.WU_PER_M   # the depth the darkest water stands for
const STILL_RIPPLE := 0.07   # how much a ripple lightens still water, and water as fast as FASTEST
const FAST_RIPPLE := 0.30
const FASTEST: float = 2.0 * WorldScaleRef.WU_PER_M   # a second


static func image(river: River, seed_value: int) -> Image:
	var texels: float = TerrainArt.RESOLUTION_SCALE
	var w: int = maxi(2, int(river.rect.size.x * texels))
	var h: int = maxi(2, int(river.rect.size.y * texels))
	var ripple := TerrainArt._noise(seed_value + 6, 0.12)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(h):
		for x in range(w):
			var pos: Vector2 = river.rect.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / texels
			var depth: float = river.depth_at(pos)
			var c: Color = BANK if depth <= 0.0 else SHALLOW.lerp(DEEP, clampf(depth / DARKEST, 0.0, 1.0))
			# Ripples run with the stream: the noise is stretched along the flow.
			var along := Vector2(x * 0.25, y) if river.flow == 0 else Vector2(x, y * 0.25)
			var white: float = lerpf(STILL_RIPPLE, FAST_RIPPLE, minf(1.0, river.current_at(pos).length() / FASTEST))
			img.set_pixel(x, y, c.lightened(white * (ripple.get_noise_2dv(along) + 1.0)))
	return img
