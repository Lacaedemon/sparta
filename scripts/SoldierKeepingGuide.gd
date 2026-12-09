class_name SoldierKeepingGuide
extends RefCounted
## The guide of a block keeping on its men (SoldierKeeping): the file leader the front dresses
## on (SoldierKeepingPlan). He alone walks a path (Unit.guide_path); with none he stands, holding
## by his own body, never by a remembered point. When he falls the role passes to the leader of
## the next file to his left, who stands in the front rank already, so no man of the front steps
## back to dress on a man a rank behind; the old guide's file then dresses on its left and its
## next man steps up level with the front.

const NONE := SoldierKeepingPlan.NONE


## The guide's mark this tick, and how many points of his path he has passed: the first point of
## `path` (points he walks in turn) unless he stands within `reach` of it and another follows, in
## which case he heads for the next. "beyond" is how far his path runs on past the mark, which he
## need not brake for: he slows only for where it ends (SoldierBodies). Returns {"mark", "passed",
## "beyond"}; with no path, where he stands.
static func step(pos: Vector2, path: PackedVector2Array, reach: float) -> Dictionary:
	if path.is_empty():
		return {"mark": pos, "passed": 0, "beyond": 0.0}
	var passed: int = 0
	while passed + 1 < path.size() and pos.distance_to(path[passed]) <= reach:
		passed += 1
	var beyond: float = 0.0
	for p in range(passed + 1, path.size()):
		beyond += path[p - 1].distance_to(path[p])
	return {"mark": path[passed], "passed": passed, "beyond": beyond}


## Whether `unit`'s guide has walked his route (Unit.guide_route): he stands within one tick's
## step at his gait of its last point, moving no faster than one tick of his body's acceleration
## can stop. On a march whose queued legs follow on in his route, the leg he is on is walked when
## he heads on past its end (step), at whatever pace he carries. With no guide or no route there
## is nothing to walk; a march order that has not yet reached the men (order_response_delay) is
## still to walk, whatever state the unit is in.
static func arrived(unit: Unit, delta: float) -> bool:
	if unit.marches_on_guide() and unit._order_response_timer > 0.0:
		return false
	var n: int = mini(unit.soldiers, unit._sim_soldier_pos.size())
	var guide: int = SoldierKeepingPlan.plan(unit._sim_soldier_file.slice(0, n), unit.soldier_ranks(n),
			unit.keep_guide_file)["guide"]
	if guide == NONE:
		return true
	var route: PackedVector2Array = unit.guide_route(guide)
	if route.is_empty():
		return true
	if unit.marches_on_guide() and route.size() > 1:
		return step(unit._sim_soldier_pos[guide], route, 2.0 * unit.soldier_body_radius())["passed"] > 0
	var stop: float = maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR) * delta
	return unit._sim_soldier_pos[guide].distance_to(route[route.size() - 1]) \
			<= unit.guide_speed() * delta and unit._sim_body_vel[guide].length() <= stop


## After `unit`'s guide (man `guide`, NONE when the block does not keep on its men) has passed
## `passed` points of his route this tick: drops them, from guide_path, or while a march order is
## on its way (order_response_delay) from what he holds; otherwise keeps what he walks now
## (Unit.guide_route, Unit.guide_speed) for the next order's delay. Off its men he holds nothing,
## and the block notes whether its men kept on each other (Unit._kept_on_men).
static func hold(unit: Unit, guide: int, passed: int) -> void:
	unit._kept_on_men = guide != NONE
	if guide == NONE:
		unit._guide_held_route = PackedVector2Array()
		unit._guide_held_pace = 0.0
		return
	if unit.marches_on_guide() and unit._order_response_timer > 0.0:
		if passed > 0:
			unit._guide_held_route = unit._guide_held_route.slice(passed)
		return
	# On a march the points he passes are the ends of its legs, which the legs retire themselves
	# (Unit._think); only a path of his own is walked off point by point.
	if passed > 0 and not unit.marches_on_guide():
		unit.guide_path = unit.guide_path.slice(passed)
	unit._guide_held_route = unit.guide_route(guide)
	unit._guide_held_pace = unit.guide_speed()


## `unit` drops all it kept of its men keeping on each other: what the guide holds, whether they
## kept, and a form-up under way. A rout and a demotion to the far tier leave no men to keep.
static func forget(unit: Unit) -> void:
	hold(unit, NONE, 0)
	unit._forming_on_new_front = false


## Before a casualty pass trims `unit`'s arrays (SoldierMelee.reap): if the guide is among the
## dead, the role passes to the leader of the nearest file to his left whose leader lives, or,
## with none, to his right (Unit.keep_guide_file); his path moves with it, by the interval across
## the front between the two men, so the new guide walks the old one's line one interval over. With no file
## to pass to, the next man of his own file leads it and stays guide. The role passes whenever the
## block keeps on its men at all (Unit.relational_keeping), on its march or not, so it never hangs
## on what the unit did this tick.
static func pass_on(unit: Unit) -> void:
	var n: int = unit._sim_soldier_pos.size()
	if n == 0 or not unit.relational_keeping or unit._sim_soldier_hp.size() < n \
			or unit._sim_soldier_file.size() < n or unit._sim_soldier_facing.size() < n:
		return
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var k: Dictionary = SoldierKeepingPlan.plan(files, unit.soldier_ranks(n), unit.keep_guide_file)
	var guide: int = k["guide"]
	if guide == NONE or unit._sim_soldier_hp[guide] > 0.0:
		return
	var leaders: PackedInt32Array = k["leaders"]
	var best: int = NONE
	for i in range(n):
		if leaders[i] != NONE or unit._sim_soldier_hp[i] <= 0.0 or i == guide:
			continue
		if best == NONE or _nearer(files[i], files[best], files[guide]):
			best = i
	if best == NONE:
		return
	unit.keep_guide_file = files[best]
	# Across his own front only: how far behind the front he stands is his own closing up, which
	# the old guide's line does not carry.
	var face: Vector2 = unit._sim_soldier_facing[best].normalized()
	var right: Vector2 = Vector2(-face.y, face.x)
	var shift: Vector2 = right * (unit._sim_soldier_pos[best] - unit._sim_soldier_pos[guide]).dot(right)
	unit.guide_path = _shifted(unit.guide_path, shift)
	unit._guide_held_route = _shifted(unit._guide_held_route, shift)


## `points` moved by `shift`, in a new array: a snapshot may hold the old one.
static func _shifted(points: PackedVector2Array, shift: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array(points)
	for p in range(out.size()):
		out[p] += shift
	return out


## Whether file `a` is a nearer successor than file `b` to the guide's file `g`: nearer first,
## and of two as near, the one to his left.
static func _nearer(a: int, b: int, g: int) -> bool:
	var da: int = absi(a - g)
	var db: int = absi(b - g)
	return da < db or (da == db and a < b)
