class_name RiseArt
extends RefCounted
## The picture of a map's rises, laid over the grass: the sides that face the light are paler and the far sides
## darker, the more so the steeper, with a contour line every `contour` of height. Nothing here is read by the sim.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const LIGHT_FROM := Vector2(-0.6, -0.8)
const LIT := Color(1.0, 0.97, 0.75)
const SHADE := Color(0.05, 0.08, 0.02)
const STRONGEST := 0.45     # how much of the grass the deepest shade hides
const FULL_GRADE := 0.30    # the slope shaded the most
const CONTOUR: float = 0.5 * WorldScaleRef.WU_PER_M
const CONTOUR_ALPHA := 0.30


## The ground `rises` cover, as one rect.
static func covers(rises: Array[Rise]) -> Rect2:
	var out: Rect2 = rises[0].rect
	for rise in rises:
		out = out.merge(rise.rect)
	return out


static func image(rises: Array[Rise], contour: float = CONTOUR) -> Image:
	var over: Rect2 = covers(rises)
	var texels: float = TerrainArt.RESOLUTION_SCALE
	var w: int = maxi(2, int(over.size.x * texels))
	var h: int = maxi(2, int(over.size.y * texels))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var above := PackedInt32Array()   # which contour each spot of the row above stands over
	above.resize(w)
	for y in range(h):
		var left: int = 0
		for x in range(w):
			var pos: Vector2 = over.position + (Vector2(x, y) + Vector2(0.5, 0.5)) / texels
			var slope := Vector2.ZERO
			var high: float = 0.0
			for rise in rises:
				slope += rise.slope_at(pos)
				high += rise.height_at(pos)
			# Ground that climbs away from the light faces it.
			var lit: float = clampf(-slope.dot(LIGHT_FROM) / FULL_GRADE, -1.0, 1.0)
			var band: int = floori(high / contour)
			var line: bool = band != left and x > 0 or band != above[x] and y > 0
			left = band
			above[x] = band
			var c: Color = LIT if lit > 0.0 else SHADE
			c.a = absf(lit) * STRONGEST
			img.set_pixel(x, y, c.blend(Color(SHADE, CONTOUR_ALPHA)) if line else c)
	return img
