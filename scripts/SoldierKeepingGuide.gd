class_name SoldierKeepingGuide
extends RefCounted
## The guide of a block keeping on its men (SoldierKeeping): the file leader the front dresses
## on (SoldierKeepingPlan). He alone walks a path (Unit.guide_path); with none he stands, holding
## by his own body, never by a remembered point. When he falls the role passes to the leader of
## the next file to his left, who stands in the front rank already, so no man of the front steps
## back to dress on a man a rank behind; the old guide's file then dresses on its left and its
## next man steps up level with the front.

const NONE := SoldierKeepingPlan.NONE


## Bisection steps that solve corner_speed's turn: enough to bring the root to a float's
## precision over any speed the sim has. A numerical precision, not a margin on the model.
const TURN_SOLVE_STEPS := 40


## The guide's mark this tick, and how many points of his path he has passed: the first point of
## `path` (points he walks in turn) unless he stands within `reach` of it and another follows, in
## which case he heads for the next. "short" is how far short of the mark he turns for the next
## point (`reach`, or none at the path's end) and "carry" the speed he may still have there
## (SoldierBodies brakes him to it): none at the end, and at a point he walks on from, no more than
## he can brake from to every later turn and the end at his body's acceleration `accel`, and no
## more than he can turn at (corner_speed) toward the speed he then steers for, that same braking
## speed at his gait `pace` at most. He turns his reach short of a point, back along the way he
## came to it (from the last point that is not where it is: a point given twice is one point), and
## brakes over the way from there to where he turns for the next. Returns {"mark", "passed",
## "short", "carry"}; with no path, where he stands.
## That the guide takes a turn of his route at the pace his body allows is the sim's own
## modelling: the drill writers name each change of direction as a drilled evolution, and none
## describes a turn taken on the march at pace.
static func step(pos: Vector2, path: PackedVector2Array, reach: float, accel: float,
		pace: float) -> Dictionary:
	if path.is_empty():
		return {"mark": pos, "passed": 0, "short": 0.0, "carry": 0.0}
	var passed: int = 0
	while passed + 1 < path.size() and pos.distance_to(path[passed]) <= reach:
		passed += 1
	var carry: float = 0.0
	for k in range(path.size() - 2, passed - 1, -1):
		var into: Vector2 = path[k] - _came_from(pos, path, passed, k)
		var turns_at: Vector2 = path[k] - into.normalized() * reach
		var next_short: float = reach if k + 2 < path.size() else 0.0
		var room: float = maxf(0.0, turns_at.distance_to(path[k + 1]) - next_short)
		var braking: float = sqrt(carry * carry + 2.0 * accel * room)
		carry = minf(braking, corner_speed(into, path[k + 1] - path[k], minf(pace, braking), reach,
				accel))
	var short: float = reach if passed + 1 < path.size() else 0.0
	return {"mark": path[passed], "passed": passed, "short": short, "carry": carry}


## Where the guide came to point `k` of `path` from: the last point before it, from the mark
## (`passed`) on, that is not where it is, or where he stands.
static func _came_from(pos: Vector2, path: PackedVector2Array, passed: int, k: int) -> Vector2:
	for j in range(k - 1, passed - 1, -1):
		if path[j] != path[k]:
			return path[j]
	return pos


## The fastest a man walking along `into` can take a turn onto `onto`, steering for `after` (wu/s)
## along it, when he turns `reach` short of the point. Each tick his body moves his velocity
## straight toward the one he steers for at his acceleration `accel` (SoldierBodies), so the turn
## from v along `into` to `after` along `onto` is a change dv of
## sqrt(v^2 + after^2 - 2 v after cos(theta)), made in dv / accel, of which v sin(theta) lies
## across the new line, at accel v sin(theta) / dv. He stands reach sin(theta) off that line when
## he turns, so he does not cross it before his velocity lies along it while
## (v sin(theta))^2 / (2 accel v sin(theta) / dv) <= reach sin(theta), that is v dv <= 2 accel
## reach, whatever theta. For a reversal that keeps him short of the point (v^2 <= v dv). Returns
## `after` if that meets it, else a v under `after` that does, bisected to TURN_SOLVE_STEPS (the
## largest wherever v dv rises with v, as it does for every turn of 20 degrees or more). Straight on there is no line
## to cross and no turn to slow for: the speed is infinite. The sim's own modelling.
static func corner_speed(into: Vector2, onto: Vector2, after: float, reach: float, accel: float) -> float:
	var theta: float = absf(into.angle_to(onto))
	if theta == 0.0:
		return INF
	var cos_t: float = cos(theta)
	var bound: float = 2.0 * accel * reach
	if after * sqrt(2.0 * after * after * (1.0 - cos_t)) <= bound:
		return after
	var lo: float = 0.0
	var hi: float = after
	for _s in range(TURN_SOLVE_STEPS):
		var v: float = (lo + hi) * 0.5
		if v * sqrt(v * v + after * after - 2.0 * v * after * cos_t) <= bound:
			lo = v
		else:
			hi = v
	return lo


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
		return unit._sim_soldier_pos[guide].distance_to(route[0]) <= 2.0 * unit.soldier_body_radius()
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
	if passed > 0:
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
