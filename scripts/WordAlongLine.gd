class_name WordAlongLine
extends RefCounted
## The word on its way along the line, from officer to officer, until the unit it is meant for has it.
## Everybody passes it on to everybody in earshot (WordSpreads), and this follows the way by which that
## unit hears it first. `bearer` is OrderBearer's shape, and its "at" is the officer who has the word now.


## Take the word on by `delta` seconds, to `unit` through the units `own`. Along the front of "in"
## each officer shouts it to the next, as far as the one nearest the next unit, and they carry it with
## them if they march. He shouts it over to the next unit ("telling" counts the seconds that takes him).
## Where the next is past a shout a man runs it over, or, when the general himself can shout to nobody,
## he sends a rider.
static func step(bearer: Dictionary, unit: Unit, own: Array, rules: Dictionary, delta: float) -> void:
	var holder: Unit = OrderBearer._found(own, int(bearer["in"]))
	if holder != null:
		bearer["at"] += holder.position - bearer["stood"]
		bearer["stood"] = holder.position
	var at: Vector2 = bearer["at"]
	var shout: float = float(rules["shout"])
	var next: Unit = OrderBearer._found(own, int(bearer["via"]))
	if next == null:
		next = WordSpreads.first_told(at, holder, unit, own, shout)
	if next == null:
		_send_on(bearer)
		return
	bearer["via"] = next.uid
	var telling: float = float(rules["telling_s"])
	var hearer: Vector2 = edge_toward(next, at)
	var gap: float = at.distance_to(hearer)
	if gap > 0.0 and holder != null and bearer["telling"] == 0.0:
		var nearest: Vector2 = edge_toward(holder, next.position)
		var pace: float = shout / telling * delta
		if at.distance_to(nearest) > pace:
			bearer["at"] = at.move_toward(nearest, pace)
			return
	bearer["telling"] += delta
	if bearer["telling"] < telling:
		return
	if gap > shout:
		_send_on(bearer)
		return
	bearer["at"] = hearer
	bearer.merge({"in": next.uid, "stood": next.position, "via": -1, "telling": 0.0}, true)
	if next == unit:
		bearer["wait"] = OrderBearer.pass_down(unit, rules)


static func _send_on(bearer: Dictionary) -> void:
	bearer.merge({"by": OrderCarriage.Reading.RIDER, "on_foot": int(bearer["in"]) >= 0, "via": -1,
			"in": -1}, true)


## Where in `unit`'s block the man nearest to `goal` stands. `half` is the block's half extents, for a
## caller who has them by him.
static func edge_toward(unit: Unit, goal: Vector2, half: Vector2 = unit._formation_local_half_extents()) -> Vector2:
	var turned: float = unit.soldier_block_world_angle()
	return unit.position + (goal - unit.position).rotated(-turned).clamp(-half, half).rotated(turned)


## The ground between the edges of two blocks, in world units.
static func gap_between(a: Unit, b: Unit) -> float:
	return maxf(0.0, OrderBearer.gap_to(a.position, b) - FormationTier.support_reach(
			a._formation_local_half_extents(), a.soldier_block_world_angle(), b.position - a.position))


## `own`, the nearest to `at` first.
static func nearest_first(own: Array, at: Vector2) -> Array:
	var out: Array = own.duplicate()
	out.sort_custom(func(a: Unit, b: Unit) -> bool:
		var da: float = a.position.distance_squared_to(at)
		var db: float = b.position.distance_squared_to(at)
		return da < db if da != db else a.uid < b.uid)
	return out
