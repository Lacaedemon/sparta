class_name RunRoundFoes
extends RefCounted
## A routed man with a foe standing in the way he wants to run goes round him, not into him: he has
## seen him, and a man running for his life takes the open ground beside an armed man. No source
## held here tells of it: it is the sim's own reading.


## `own`, the way man `i` of `unit` wants to run, when no foe he can see stands in it within twice
## his reach; else the way nearest it (SoldierLookRound.TURNS), first to the side the foe does not
## stand to, that no foe stands in and no rock (`grown`, grown by a body radius) shuts. With no such
## way he keeps to his own.
static func way(unit: Unit, i: int, own: Vector2, grown: Array[Rect2]) -> Vector2:
	if own == Vector2.ZERO:
		return own
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var look: float = 2.0 * unit.soldier_reach()
	var foes := PackedVector2Array()
	var room: float = 0.0
	for foe in SoldierCornered.foes_near(unit, pos, look):
		room = maxf(room, unit.soldier_body_radius() + foe.soldier_body_radius())
		for p in foe.seen_bodies():
			if pos.distance_squared_to(p) <= look * look \
					and not GrownRock.rock_between(pos, p, grown):
				foes.push_back(p - pos)
	var ahead: Vector2 = _nearest_in(foes, own, room)
	if ahead == Vector2.ZERO:
		return own
	var side: float = -1.0 if own.cross(ahead) > 0.0 else 1.0   # away from him
	for turn in SoldierLookRound.TURNS:
		for s in [side, -side]:
			var to: Vector2 = own.rotated(turn * float(s))
			if _nearest_in(foes, to, room) == Vector2.ZERO \
					and not GrownRock.rock_between(pos, pos + to * look, grown):
				return to
	return own


## The nearest of `foes` (offsets from the man) in the lane along `to`, `room` wide to either side;
## zero when it is clear.
static func _nearest_in(foes: PackedVector2Array, to: Vector2, room: float) -> Vector2:
	var best := Vector2.ZERO
	for off in foes:
		if off.dot(to) > 0.0 and absf(off.cross(to)) < room \
				and (best == Vector2.ZERO or off.length_squared() < best.length_squared()):
			best = off
	return best
