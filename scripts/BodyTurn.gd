class_name BodyTurn
extends RefCounted
## How each man's body is turned. The way he is to face (Unit._sim_soldier_facing) can change at once: a
## word of command, a foe on his flank, a new way to run. His body (Unit._sim_body_facing) comes round to it
## at his own pace, each man for himself. A man on the ground does not turn. What a man sees, what his shield
## covers and how he is drawn go by his body; who stands beside and before him in the block, by the way he is
## to face.


## Radians a second the men of `unit` turn at where they stand: a man on foot turns about in half a second,
## a rider's horse in one.
static func rate(unit: Unit) -> float:
	return Unit.TURN_RATE if unit.is_cavalry else Unit.CONVERSIO_TURN_RATE


## Every man of `unit` turns on toward the way he is to face, for `delta` seconds.
static func step(unit: Unit, delta: float) -> void:
	if unit._sim_body_facing == unit._sim_soldier_facing:
		return
	join(unit)
	var to: PackedVector2Array = unit._sim_soldier_facing
	var body: PackedVector2Array = unit._sim_body_facing
	var turn: float = rate(unit) * delta
	for i in range(body.size()):
		if body[i] == to[i] or FallenMan.is_down(unit, i):
			continue
		var off: float = body[i].angle_to(to[i])
		body[i] = to[i] if absf(off) <= turn else body[i].rotated(signf(off) * turn)
	unit._sim_body_facing = body
	unit._render_dirty = true


## Gives a man who has just joined `unit` a body that stands as he is to face.
static func join(unit: Unit) -> void:
	var had: int = unit._sim_body_facing.size()
	var n: int = unit._sim_soldier_facing.size()
	unit._sim_body_facing.resize(n)
	for i in range(had, n):
		unit._sim_body_facing[i] = unit._sim_soldier_facing[i]


## The way man `i` of `unit` is turned; the unit's heading for a man it has no body of.
static func of(unit: Unit, i: int) -> Vector2:
	return unit._sim_body_facing[i] if i >= 0 and i < unit._sim_body_facing.size() else unit.facing
