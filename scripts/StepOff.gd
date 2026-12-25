class_name StepOff
extends RefCounted
## How a block close up to friends or rock starts on its way round them. Turned where it stands, it would
## swing its corners and its last ranks into them. So its guide first leads it straight ahead, or straight
## back at a walk with its front held (as men withdraw from a wall in Xenophon, Cyropaedia 7.5.6),
## until it has room to turn (Unit.corner_clearance), and goes on from there. That men used it to get clear
## of friends is the sim's own reading, resting on solid bodies.


## The way `found` (KeptWay.look) for `unit` to `to`, with "off", the point it marches straight to first,
## put before its points where it has no room to turn where it stands. As found where it need not turn,
## bends round nobody, or has nowhere to step off to.
static func first(unit: Unit, to: Vector2, ways: RouteRoundBoxes, found: Dictionary) -> Dictionary:
	var points: PackedVector2Array = found["points"]
	if points.is_empty() or not found["round"] or has_room(unit.position, ways):
		return found
	var along: float = unit.facing.dot(unit.position.direction_to(points[0]))
	if along >= cos(unit.gap_turn_within):
		return found
	var ahead: Vector2 = unit.facing if along >= 0.0 else -unit.facing
	for way: Vector2 in [ahead, -ahead]:
		var off: Vector2 = _clear_ground(unit, way, ways)
		if off.is_finite():
			ways._clear_of.clear()   # known of the legs from where it stands
			var on: PackedVector2Array = ways.find(off, to)
			if not on.is_empty():
				return found.merged({"points": PackedVector2Array([off]) + on, "off": off}, true)
	return found


## Whether a block at `at` can turn there clear of every box.
static func has_room(at: Vector2, ways: RouteRoundBoxes) -> bool:
	return not ways.boxes.any(func(b: KeepOffBox) -> bool: return b.crowds(at, ways.corner_clearance))


## Whether the way `unit` keeps to has it stepping off, its front held.
static func on_leg(unit: Unit) -> bool:
	var points: PackedVector2Array = unit._kept_way.get("points", PackedVector2Array())
	return not points.is_empty() and unit._kept_way.get("off", Vector2.INF) == points[0]


## Whether `unit` is still on its way to `point`, where it has room to turn: it goes all the way there.
static func under_way(unit: Unit, way: Dictionary, point: Vector2) -> bool:
	return way.get("off", Vector2.INF) == point \
			and unit.position.distance_to(point) > unit.soldier_body_radius()


## The nearest ground straight along `way` from `unit` where it has room to turn, no farther than a box
## it touches can crowd it; Vector2.INF where there is none, or the way there is shut.
static func _clear_ground(unit: Unit, way: Vector2, ways: RouteRoundBoxes) -> Vector2:
	var gone: float = 0.0
	while gone < 2.0 * ways.corner_clearance:
		gone += unit.file_pitch_wu()
		var at: Vector2 = unit.position + way * gone
		if has_room(at, ways):
			return at if ways._field.has_point(at) \
					and KeptWay.is_open(ways, unit.position, PackedVector2Array([at])) else Vector2.INF
	return Vector2.INF
