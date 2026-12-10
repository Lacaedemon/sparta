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
## which case he heads on (_going_to: past any point within his reach of that one, which he would
## reach with it). "short" is how far short of the mark he turns for the next point (`reach`, or
## none at the path's end) and "carry" the speed he may still have there (SoldierBodies brakes him
## to it): none at the end, and at a point he walks on from, no more than he can turn at
## (corner_speed) and then brake from to the next turn or the end (turn_room) at his body's
## acceleration `accel`. He turns his reach short of a point, back along the way he came to it
## (_came_from), steers from there straight for the point he goes on to, and brakes over that way,
## less his reach of it if he walks on from it too. Returns {"mark", "passed", "short", "carry"};
## with no path, where he stands.
## Each tick walks the chain back from the end, though only its last term reads `pos`: a handful
## of closed-form terms for one man a block, so it is not cached.
## That the guide takes a turn of his route at the pace his body allows is the sim's own
## modelling: the drill writers name each change of direction as a drilled evolution, and none
## describes a turn taken on the march at pace.
static func step(pos: Vector2, path: PackedVector2Array, reach: float, accel: float) -> Dictionary:
	if path.is_empty():
		return {"mark": pos, "passed": 0, "short": 0.0, "carry": 0.0}
	var n: int = path.size()
	var passed: int = 0
	while passed + 1 < n and pos.distance_to(path[passed]) <= reach:
		passed = _going_to(path, passed, reach)
	var carries := PackedFloat64Array()
	carries.resize(n)   # all 0: he stands at the end
	for k in range(n - 2, passed - 1, -1):
		var j: int = _going_to(path, k, reach)
		var into: Vector2 = path[k] - _came_from(pos, path, passed, k, reach)
		var turns_at: Vector2 = path[k] - into.normalized() * reach
		var next_short: float = reach if j + 1 < n else 0.0
		var room: float = maxf(0.0, turns_at.distance_to(path[j]) - next_short)
		carries[k] = minf(corner_speed(into, path[j] - path[k], reach, accel),
				turn_room(into, path[j] - turns_at, carries[j], room, accel))
	var short: float = reach if passed + 1 < n else 0.0
	return {"mark": path[passed], "passed": passed, "short": short, "carry": carries[passed]}


## The point of `path` the guide goes on to from point `k`, which sets the way he leaves it: the
## first after it that lies farther than his `reach` from it, else the last. A point within his
## reach of `k` he reaches with `k`, so it does not set the way: the mirror of _came_from.
static func _going_to(path: PackedVector2Array, k: int, reach: float) -> int:
	for j in range(k + 1, path.size()):
		if path[j].distance_to(path[k]) > reach:
			return j
	return path.size() - 1


## Where the guide came to point `k` of `path` from, which sets the way he turns there: the last
## point before it, from the mark (`passed`) on, that lies farther than his `reach` from it, else
## where he stands. A point he heads on from before reaching it, a point given twice among them,
## does not set the way.
static func _came_from(pos: Vector2, path: PackedVector2Array, passed: int, k: int,
		reach: float) -> Vector2:
	for j in range(k - 1, passed - 1, -1):
		if path[j].distance_to(path[k]) > reach:
			return path[j]
	return pos


## The fastest a man walking along `into` can take a turn onto `onto` when he turns `reach` short
## of the point, his body turning first (turn_first). Through a turn theta of a right angle or
## less, his acceleration `accel` goes wholly to the part of his velocity across the new leg,
## v sin(theta), which he sheds over (v sin(theta))^2 / (2 accel); he stands reach sin(theta) off
## the new leg's line when he turns, so he does not cross it while v^2 <= 2 accel reach /
## sin(theta). Past a right angle he has nothing along the new leg to keep and brakes straight to a
## stand, over v^2 / (2 accel) along the way he came: short of the point, and of the line, while
## v^2 <= 2 accel reach. So v^2 = 2 accel reach / sin(min(theta, 90 degrees)), continuous and
## never rising with theta. Straight on there is no turn to slow for: the speed is infinite.
## With no reach or no acceleration he cannot turn at pace: 0. `onto` is the route's next leg, as
## the claim is about its line. He steers from where he turns, his reach back along `into`, so the
## way he steers turns from `into` by no more than `onto` does; as the speed never rises with the
## turn, the bound on `onto` is never looser than one on the way he steers. The sim's own modelling.
static func corner_speed(into: Vector2, onto: Vector2, reach: float, accel: float) -> float:
	var theta: float = absf(into.angle_to(onto))
	if theta == 0.0:
		return INF
	return sqrt(2.0 * accel * reach / sin(minf(theta, PI * 0.5)))


## The fastest a man walking along `into` may turn to steer along `steer` and still be at no more
## than `carry` after `room` of it. Turning first (turn_first) through phi of a right angle or
## less, he keeps v cos(phi) along it while he sheds v sin(phi) across it, in v sin(phi) / accel,
## and so walks v^2 sin(phi) cos(phi) / accel of the room before he can brake; then, if he is
## over `carry`, brakes from v cos(phi), over (v^2 cos(phi)^2 - carry^2) / (2 accel), and if not
## need not brake at all. The two together fit in `room` while
## v^2 (cos(phi)^2 + 2 sin(phi) cos(phi)) <= carry^2 + 2 accel room when he must brake, and
## v^2 sin(phi) cos(phi) <= accel room when he need not, whichever holds at the speed where he
## needs to brake no more (v cos(phi) = carry). Past a right angle he comes to a stand before
## he steers along it at all: no bound. With nothing to steer along (where he turns is where
## he goes on to) he steers straight on, and may carry `carry`. The sim's own modelling.
static func turn_room(into: Vector2, steer: Vector2, carry: float, room: float, accel: float) -> float:
	var phi: float = absf(into.angle_to(steer))
	var c: float = cos(phi)
	if c <= 0.0:
		return INF
	var across: float = sin(phi) * c
	if carry * carry * across / (c * c) > accel * room:
		return sqrt(accel * room / across)
	return sqrt((carry * carry + 2.0 * accel * room) / (c * c + 2.0 * across))


## One tick of the guide's velocity `vel` toward `desired` at his acceleration `accel`, turning
## first: the change goes first to bringing his velocity onto the way he steers (what lies across
## it, and, if he is moving back from it, all of it) and only what is left of the tick's change
## to the speed he steers for. Moving along that way already, or braking along it, or steering
## for a stand, it is the plain step. It drives the guide's body whenever the block keeps on its
## men (SoldierBodies), on a route, walking his own path, or standing. That he turns before he
## speeds up is the sim's own modelling.
static func turn_first(vel: Vector2, desired: Vector2, accel: float, delta: float) -> Vector2:
	var budget: float = accel * delta
	var speed: float = desired.length()
	if speed == 0.0:
		return vel.move_toward(desired, budget)
	var way: Vector2 = desired / speed
	var turned: Vector2 = vel.move_toward(way * clampf(vel.dot(way), 0.0, speed), budget)
	return turned.move_toward(desired, maxf(0.0, budget - vel.distance_to(turned)))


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
