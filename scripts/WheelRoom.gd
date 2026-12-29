class_name WheelRoom
extends RefCounted
## Whether a block has the room to wheel. A wheel made on one flank sweeps the whole block round it, so
## a guide whose men would swing into standing friends, rock or deep water does not call for it: the
## block keeps its front and marches aslant until it has come clear (GuideWheel). That the guide
## judges it so is the sim's own reading, resting on solid bodies.

## How far apart the fronts are at which he looks at the ground his men would stand on: the farthest
## man of a block 15 m across strays from the line between two of them by some 3 cm.
const APART := deg_to_rad(7.5)
## How much more of a box (square wu) counts as no more, for rounding.
const SAME_GROUND := 0.5   # tuned in wu


## Whether `unit`'s men, standing as they do, can all swing by `turn` (radians) round man `hinge` clear
## of friends, rock and water, and the way to `mark` is open from where that brings the block. Of a box
## his men stand on already they may not take more: swung round, those at its edge would go in among the men there.
static func has(unit: Unit, hinge: int, turn: float, mark: Vector2) -> bool:
	var ways: RouteRoundBoxes = GuideWay.ways(unit)
	var block: PackedVector2Array = _outline(unit)
	var on: Vector2 = unit._sim_soldier_pos[hinge]
	if not KeptWay.is_open(ways, on + (unit.position - on).rotated(turn), PackedVector2Array([mark])):
		return false
	var out: float = reach(block, on)
	var near: Array[KeepOffBox] = ways.boxes.filter(func(b: KeepOffBox) -> bool: return b.crowds(on, out))
	if near.is_empty():
		return true
	var taken: Array = near.map(func(b: KeepOffBox) -> float: return b.shared_with(block) + SAME_GROUND)
	var steps: int = ceili(absf(turn) / APART)
	for k in range(1, steps + 1):
		var swung: PackedVector2Array = Transform2D(turn * k / steps, on) * (Transform2D(0.0, -on) * block)
		if range(near.size()).any(func(i: int) -> bool: return near[i].shared_with(swung) > taken[i]):
			return false
	return true


## The ground `unit`'s men stand on: the line round them all, a body's half-width out.
static func _outline(unit: Unit) -> PackedVector2Array:
	var hull: PackedVector2Array = Geometry2D.convex_hull(unit._sim_soldier_pos)
	var out: Array[PackedVector2Array] = Geometry2D.offset_polygon(hull, unit.soldier_body_radius())
	return hull if out.is_empty() else out[0]


## How far the farthest of `points` is from `on`.
static func reach(points: PackedVector2Array, on: Vector2) -> float:
	var out: float = 0.0
	for p in points:
		out = maxf(out, p.distance_to(on))
	return out


## Whether a block of extents `half`, its middle `at` and its front to `front`, swings by `turn` round `hinge` (off its
## middle) clear of `boxes`.
static func swings(boxes: Array[KeepOffBox], at: Vector2, front: Vector2, half: Vector2, hinge: Vector2, turn: float) -> bool:
	var ahead: Vector2 = front * half.y
	var aside: Vector2 = front.orthogonal() * half.x
	var block := PackedVector2Array([ahead + aside - hinge, ahead - aside - hinge, -ahead - aside - hinge, aside - ahead - hinge])
	var steps: int = maxi(1, ceili(absf(turn) / APART))
	for k in range(steps + 1):
		var swung: PackedVector2Array = Transform2D(turn * k / steps, at + hinge) * block
		if boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(swung)):
			return false
	return true
