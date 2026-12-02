class_name SoldierComrades
extends RefCounted
## The comrades a routed man takes his line from: the men of his own unit he can see running ahead
## of him within his herding radius (Unit.rout_herd_radius, the R_i of Helbing, Farkas and Vicsek).
## The files have broken up in a rout; a man sees the comrades running near him and goes with them
## (SoldierFlight.Follow). Only the radius is theirs: they average the neighbours within R_i in
## every direction, weighted by the herding p alone. That he heeds only the men ahead of him, those
## he can see, each weighted by how far ahead of him he stands, is the sim's inference: a running
## man follows the backs he sees, not the men at his heels.


## The body indices of the men of `unit` that man `i` can see (RouterSight: his sight and his line of
## sight), that stand ahead of him along `own` and within Unit.rout_herd_radius of him. A man past
## that radius or his sight, or not ahead, is passed over before any sightline is traced to him.
## `cells` (SoldierComradeCells.grid, built once a tick) limits the scan to the men near him;
## without it every man of the unit is scanned. Either way the comrades, and their order, are the
## same.
static func ahead(unit: Unit, i: int, own: Vector2, frame: int,
		cells: Dictionary = {}) -> PackedInt32Array:
	var out := PackedInt32Array()
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var perceive: bool = SoldierFlight.perceive_threats and frame == SoldierFlight._frame
	var seer: RefCounted = RouterSight.perception()
	var near: Dictionary = seer.sight_near(unit, i) if perceive else {}
	var reach: float = seer.sight_of(unit) if perceive else unit.sight_range
	for f in near.get("factors", PackedFloat64Array()):
		reach = maxf(reach, seer.sight_of(unit) * f)
	reach = minf(reach, unit.rout_herd_radius)
	var reach_sq: float = reach * reach
	for j in SoldierComradeCells.candidates(unit, pos, cells):
		var q: Vector2 = unit._sim_soldier_pos[j]
		if j == i or (q - pos).dot(own) <= 0.0 or pos.distance_squared_to(q) > reach_sq:
			continue
		if not perceive or seer.sees_from(near, unit, i, q):
			out.push_back(j)
	return out


## Man `i`'s direction once he takes a line from his comrades ahead (`comrades`, ahead): `own`
## turned by rout_herding times how far ahead of him they are, each up to one rank `pitch` (0
## beside him, so there is no switch in who leads; the ramp is the sim's inference). HERD turns him
## toward their mean run (the mixed direction of Helbing, Farkas and Vicsek, over the comrades
## ahead rather than all round), the less the more they disagree; COLUMN toward the place a rank
## pitch behind the nearest of them.
static func line(unit: Unit, i: int, own: Vector2, comrades: PackedInt32Array,
		pitch: float) -> Vector2:
	if comrades.is_empty() or unit.rout_follow == SoldierFlight.Follow.ALONE or pitch <= 0.0:
		return own
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var runs := Vector2.ZERO
	var weight: float = 0.0
	var counted: int = 0
	var nearest: int = -1
	for j in comrades:
		var run: Vector2 = unit._sim_body_vel[j]
		if run.length_squared() <= 0.000001:
			continue
		var w: float = clampf((unit._sim_soldier_pos[j] - pos).dot(own) / pitch, 0.0, 1.0)
		runs += run.normalized() * w
		weight += w
		counted += 1
		if nearest < 0 or pos.distance_squared_to(unit._sim_soldier_pos[j]) \
				< pos.distance_squared_to(unit._sim_soldier_pos[nearest]):
			nearest = j
	if counted == 0 or weight <= 0.0 or runs.length_squared() <= 0.000001:
		return own
	var w_all: float = unit.rout_herding * weight / float(counted)
	# Their mean run, its length how far they agree (1 all one way, near 0 split round both sides):
	# comrades streaming round either side of a block pull him into neither.
	var to: Vector2 = runs / weight
	if unit.rout_follow == SoldierFlight.Follow.COLUMN:
		var lead: Vector2 = unit._sim_body_vel[nearest].normalized()
		var to_place: Vector2 = SoldierFollow.place(unit._sim_soldier_pos[nearest],
				Vector2(0.0, pitch), lead) - pos
		to = to_place.normalized() if to_place.length_squared() > 0.000001 else lead
		w_all = unit.rout_herding * clampf((unit._sim_soldier_pos[nearest] - pos).dot(own) / pitch,
				0.0, 1.0)
	var mixed: Vector2 = own * (1.0 - w_all) + to * w_all
	return mixed.normalized() if mixed.length_squared() > 0.000001 else own
