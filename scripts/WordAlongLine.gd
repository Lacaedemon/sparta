class_name WordAlongLine
extends RefCounted
## The word on its way along the line, from officer to officer, and which unit it goes to next: the first
## on the way that passes through the fewest units, each within a shout of the one before. `bearer` is
## OrderBearer's shape, and its "at" is the officer who has the word now.


## Take the word on by `delta` seconds, to `unit` through the units `own`. Along the front of "in"
## each officer shouts it to the next, and they carry it with them if they march. From their edge the
## last shouts it over to the next unit ("telling" counts the seconds that takes him). Where the next is
## past a shout a man runs it over, or, when the general himself can shout to nobody, he sends a rider.
static func step(bearer: Dictionary, unit: Unit, own: Array, rules: Dictionary, delta: float) -> void:
	var holder: Unit = OrderBearer._found(own, int(bearer["in"]))
	if holder != null:
		bearer["at"] += holder.position - bearer["stood"]
		bearer["stood"] = holder.position
	var at: Vector2 = bearer["at"]
	var shout: float = float(rules["shout"])
	var next: Unit = OrderBearer._found(own, int(bearer["via"]))
	if next == null:
		next = next_hand(at, holder, unit, own, shout)
	if next == null:
		_send_on(bearer)
		return
	bearer["via"] = next.uid
	var telling: float = float(rules["telling_s"])
	var gap: float = OrderBearer.gap_to(at, next)
	if gap > 0.0 and holder != null and OrderBearer.gap_to(at, holder) == 0.0:
		bearer["at"] = at.move_toward(next.position, shout / telling * delta)
		return
	bearer["telling"] += delta
	if bearer["telling"] < telling:
		return
	if gap > shout:
		_send_on(bearer)
		return
	bearer["at"] = at.move_toward(next.position, gap + 0.5 * next.file_pitch_wu())
	bearer.merge({"in": next.uid, "stood": next.position, "via": -1, "telling": 0.0}, true)
	if next == unit:
		bearer["wait"] = OrderBearer.pass_down(unit, rules)


static func _send_on(bearer: Dictionary) -> void:
	bearer.merge({"by": OrderCarriage.Reading.RIDER, "on_foot": int(bearer["in"]) >= 0, "via": -1,
			"in": -1}, true)


## The unit to hand the word to, from `holder` (or from the general at `at` when null), on its way to
## `goal` through the units `own`. Null when some gap on every way is wider than `shout`.
static func next_hand(at: Vector2, holder: Unit, goal: Unit, own: Array, shout: float) -> Unit:
	var first: Dictionary = {}   # uid -> the unit the word went to first on its way there
	var reached: Array = []
	for u: Unit in _nearest_first(own, at):
		var gap: float = OrderBearer.gap_to(at, u) if holder == null else gap_between(holder, u)
		if u != holder and gap <= shout:
			first[u.uid] = u
			reached.append(u)
	var i: int = 0
	while i < reached.size():
		var from: Unit = reached[i]
		if from == goal:
			return first[goal.uid]
		for u: Unit in own:
			if u != holder and not first.has(u.uid) and gap_between(from, u) <= shout:
				first[u.uid] = first[from.uid]
				reached.append(u)
		i += 1
	return null


## The ground between the edges of two blocks, in world units.
static func gap_between(a: Unit, b: Unit) -> float:
	return maxf(0.0, OrderBearer.gap_to(a.position, b) - FormationTier.support_reach(
			a._formation_local_half_extents(), a.soldier_block_world_angle(), b.position - a.position))


static func _nearest_first(own: Array, at: Vector2) -> Array:
	var out: Array = own.duplicate()
	out.sort_custom(func(a: Unit, b: Unit) -> bool:
		var da: float = a.position.distance_squared_to(at)
		var db: float = b.position.distance_squared_to(at)
		return da < db if da != db else a.uid < b.uid)
	return out
