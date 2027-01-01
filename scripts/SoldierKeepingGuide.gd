class_name SoldierKeepingGuide
extends RefCounted
## The guide of a block keeping on its men (SoldierKeeping): the file leader the front dresses
## on (SoldierKeepingPlan). He alone walks a path (Unit.guide_path); with none he stands, holding
## by his own body, never by a remembered point. When he falls the role passes to the leader of
## the next file to his left, who stands in the front rank already, so no man of the front steps
## back to dress on a man a rank behind; the old guide's file then dresses on its left and its
## next man steps up level with the front. While a reserve's file comes up to his right the guide keeps
## the role, and gives it to that file's head once he stands level (give_to_the_right).

const NONE := SoldierKeepingPlan.NONE


## The guide's mark this tick, and how many points of his path he has passed: the first point of
## `path` (points he walks in turn) unless he stands within `reach` of it and another follows, in
## which case he heads on (_going_to: past any point within his reach of that one, which he
## reaches with it). "short" is how far short of the mark he turns for the next point (`reach`, or
## none at the path's end) and "carry" the speed he may still have there (SoldierBodies brakes him
## to it): none at the end, and at a point he walks on from, no more than he can turn at
## (corner_speed) and then brake from to the next turn or the end (turn_room) at his body's
## acceleration `accel`. The points he walks are the mark and each he goes on to from the last
## (_going_to). He turns his reach short of each, back along the way he comes to it, which is
## from where he stands to the mark and from where he turned at the last to each after; from
## there he steers straight for the next, and brakes over that way, less his reach of it if he
## walks on from it too. Returns {"mark", "passed", "short", "carry"}; with no path, where he
## stands.
## Each tick walks the points forward from where he stands and the carries back from the end: a
## handful of closed-form terms a point for one man a block, so it is not cached.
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
	var walks := PackedInt32Array([passed])
	var intos := PackedVector2Array()
	var turns_at := PackedVector2Array()
	var came: Vector2 = pos
	while walks[-1] + 1 < n:
		var k: int = walks[-1]
		intos.append(path[k] - came)
		came = path[k] - intos[-1].normalized() * reach
		turns_at.append(came)
		walks.append(_going_to(path, k, reach))
	var carry: float = 0.0   # he stands at the end
	for i in range(walks.size() - 2, -1, -1):
		var on_to: Vector2 = path[walks[i + 1]]
		var next_short: float = reach if i + 2 < walks.size() else 0.0
		var room: float = maxf(0.0, turns_at[i].distance_to(on_to) - next_short)
		carry = minf(corner_speed(intos[i], on_to - path[walks[i]], reach, accel),
				turn_room(intos[i], on_to - turns_at[i], carry, room, accel))
	var short: float = reach if passed + 1 < n else 0.0
	return {"mark": path[passed], "passed": passed, "short": short, "carry": carry}


## The point of `path` the guide goes on to from point `k`: the first after it that lies farther
## than his `reach` from it, else the last. A point within his reach of `k` he reaches with `k`,
## so he never walks to it, and it sets neither the way he leaves `k` nor the way he comes to the
## next.
static func _going_to(path: PackedVector2Array, k: int, reach: float) -> int:
	for j in range(k + 1, path.size()):
		if path[j].distance_to(path[k]) > reach:
			return j
	return path.size() - 1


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
## he steers along it at all, so the room ahead sets no bound here (INF); corner_speed bounds
## that turn, as he brakes to a stand short of the point. With nothing to steer along (where he
## turns is where he goes on to) he steers straight on, and may carry `carry`. The sim's own
## modelling.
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
## native/src/ copies this in C++ (native/README.md): change both together.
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
	var guide: int = guide_of(unit)
	if guide == NONE:
		return true
	var route: PackedVector2Array = unit.guide_route(guide)
	if route.is_empty():
		return true
	if GuideWheel.left(unit) != 0.0 or not GuideWay.on_last_leg(unit):
		return false
	if unit.marches_on_guide() and route.size() > 1:
		return unit._sim_soldier_pos[guide].distance_to(route[0]) <= unit.guide_reach()
	return stands_at_end(unit, guide, delta)


## Whether man `guide` stands at the last point of his route, no faster than one tick of his body's
## acceleration can stop: within one tick's step at his gait of it, or as near as an ordinary block
## comes to its mark (MarchHeld.ARRIVED) and, having stepped off (Unit._stepped_off), no nearer than on
## the last tick, as the men who stand there let him come no farther.
static func stands_at_end(unit: Unit, guide: int, delta: float) -> bool:
	var route: PackedVector2Array = unit.guide_route(guide)
	if guide == NONE or route.is_empty():
		return false
	var stop: float = maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR) * delta
	if unit._sim_body_vel[guide].length() > stop:
		return false
	var end: Vector2 = route[route.size() - 1]
	var short: float = unit._sim_soldier_pos[guide].distance_to(end)
	if short <= unit.guide_speed() * delta:
		return true
	return short <= MarchHeld.ARRIVED and unit._stepped_off \
			and unit._pos_at_step.size() == unit._sim_soldier_pos.size() \
			and unit._pos_at_step[guide].distance_to(end) - short <= SoldierBodies.REST_SPEED * delta


## Which of `unit`'s men is its guide (SoldierKeepingPlan), NONE when it has none.
static func guide_of(unit: Unit) -> int:
	var n: int = mini(unit.soldiers, unit._sim_soldier_pos.size())
	return SoldierKeepingPlan.of(unit, n)["guide"]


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
## block can keep on its men at all (Unit.can_keep_relationally), on its march or not, so it never
## hangs on what the unit did this tick.
static func pass_on(unit: Unit) -> void:
	var n: int = unit._sim_soldier_pos.size()
	if n == 0 or not unit.can_keep_relationally() or unit._sim_soldier_hp.size() < n \
			or unit._sim_soldier_file.size() < n or unit._sim_soldier_facing.size() < n:
		return
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var k: Dictionary = SoldierKeepingPlan.of(unit, n)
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
	unit.guide_awaits_right = false   # the fallen man's to give: who takes it from him keeps it
	take_over(unit, guide, best, files[best])


## Where a reserve's file is coming up to the guide's right (Unit.guide_awaits_right), he gives the
## role to the right-hand file's head once that man stands level with him: no further behind, the way
## the guide faces, than one tick's step at his gait. Until then the newcomer dresses on his left
## like the rest, and the front does not fall back to him.
static func give_to_the_right(unit: Unit, delta: float) -> void:
	if not unit.guide_awaits_right or GuideWheel.left(unit) != 0.0:
		return   # nobody waits, or the block is wheeling round him
	var n: int = mini(unit.soldiers, unit._sim_soldier_pos.size())
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var guide: int = SoldierKeepingPlan.of(unit, n)["guide"]
	var right: int = SoldierKeepingPlan.plan(files, ranks, -1, GuideFlank.about(unit))["guide"]
	if guide == NONE:
		return
	var up: float = (unit._sim_soldier_pos[right] - unit._sim_soldier_pos[guide]).dot(
			GuideFlank.fronts(unit)[guide].normalized())
	if up >= -unit.guide_speed() * delta and _in_his_interval(unit, guide, right):
		unit.guide_awaits_right = false
		take_over(unit, guide, right, -1)


## Whether man `right`, who leads `unit`'s right-hand file, stands within a man's breadth of the interval from
## man `guide` that the files between them take up: neither past it nor still crowded in on him.
static func _in_his_interval(unit: Unit, guide: int, right: int) -> bool:
	var face: Vector2 = GuideFlank.fronts(unit)[guide].normalized()
	var out: float = (unit._sim_soldier_pos[right] - unit._sim_soldier_pos[guide]).dot(Vector2(-face.y, face.x))
	var between: int = absi(unit._sim_soldier_file[right] - unit._sim_soldier_file[guide])
	return absf(out - between * unit.file_pitch_wu()) <= 2.0 * unit.soldier_body_radius()


## The leader of `unit`'s right-hand file, or of its left-hand one if not `right`: the man who goes first in it.
static func leads_from(unit: Unit, right: bool) -> int:
	var n: int = mini(unit.soldiers, unit._sim_soldier_pos.size())
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var file: int = -1
	if not right:
		file = files[0]
		for f in files:
			file = mini(file, f)
	return SoldierKeepingPlan.plan(files, unit.soldier_ranks(n), file, GuideFlank.goes_about(unit))["guide"]


## Hands `unit`'s guide's role to that man (leads_from): he stands in the front rank, and the block
## wheels on him (GuideWheel).
static func lead_from(unit: Unit, right: bool) -> void:
	var to: int = leads_from(unit, right)
	var guide: int = guide_of(unit)
	if to != guide:
		take_over(unit, guide, to, -1 if right else unit._sim_soldier_file[to])


## Man `best` takes the role over from man `guide`, and `file` is what Unit.keep_guide_file then
## holds. He walks the old guide's line, moved across his own front only: how far behind the front
## he stands is his own closing up, which the old guide's line does not carry.
static func take_over(unit: Unit, guide: int, best: int, file: int) -> void:
	unit.keep_guide_file = file
	var face: Vector2 = GuideFlank.fronts(unit)[best].normalized()
	var right: Vector2 = SoldierFollow.right_of(face)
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
