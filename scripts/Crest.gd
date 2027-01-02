class_name Crest
extends RefCounted
## Whether the ground itself stands between two men: a rise whose top lies above the line from the one's eyes to the
## other's head hides him, though both stand on it. Pure but for the live battle's rises, read where none are given.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## A standing man's eyes above the ground he stands on, and the top of the man he looks for, 1.70 m tall.
const EYES: float = 1.6 * WorldScaleRef.WU_PER_M
const HEAD: float = 1.7 * WorldScaleRef.WU_PER_M
## How far apart the ground is looked at along the line. A rise high enough to hide anyone is many times wider.
const STEP: float = 0.5 * WorldScaleRef.WU_PER_M


static func live() -> Array[Rise]:
	if GroundField.active != null:
		return GroundField.active.rises
	var none: Array[Rise] = []
	return none


## The live battle's rises, or none where all of them together are lower than a man's eyes, and so hide nobody.
static func tall(rises: Array[Rise] = live(), eyes: float = EYES) -> Array[Rise]:
	var together: float = 0.0
	for rise in rises:
		together += rise.height
	if together > eyes:
		return rises
	var none: Array[Rise] = []
	return none


## Whether a man at `from` cannot see one at `to` for the `rises` between them.
static func hides(from: Vector2, to: Vector2, rises: Array[Rise], eyes: float = EYES, head: float = HEAD,
		step: float = STEP) -> bool:
	if rises.is_empty():
		return false
	var between: Array[Rise] = []
	var highest: float = 0.0
	var stands := Vector2(eyes, head)   # his eyes and the other's head, above the field
	for rise in rises:
		stands += Vector2(rise.height_at(from), rise.height_at(to))
		if PathField.segment_intersects_rect(from, to, rise.rect):
			between.append(rise)
			highest += rise.height
	if highest <= minf(stands.x, stands.y):
		return false
	var looks: int = ceili(from.distance_to(to) / step)
	for k in range(1, looks):
		var t: float = float(k) / looks
		var ground: float = 0.0
		for rise in between:
			ground += rise.height_at(from.lerp(to, t))
		if ground > lerpf(stands.x, stands.y, t):
			return true
	return false
