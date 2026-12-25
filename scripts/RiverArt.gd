class_name RiverArt
extends RefCounted
## A river's picture, drawn under the men as TerrainArt's patches are and by the same rules: a
## fixed seed, never the battle's own rolls, and nothing here is read by the sim. The water
## darkens with its depth, so a ford shows as a pale band.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const BANK := Color(0.45, 0.38, 0.24)
const SHALLOW := Color(0.50, 0.62, 0.58)
const DEEP := Color(0.10, 0.24, 0.36)
## The depth the darkest water stands for.
const DARKEST: float = 2.0 * WorldScaleRef.WU_PER_M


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
			img.set_pixel(x, y, c.lightened(0.07 * (ripple.get_noise_2dv(along) + 1.0)))
	return img
