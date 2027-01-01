class_name MarchInLine
extends RefCounted
## Blocks sent off together in line (Order.abreast) stay level. The leader of each looks to the neighbour on
## either side. Well ahead of one whom bad ground holds back, he halts his men, who close up on him, and goes
## on once that neighbour has drawn level. The next leader along sees him halt, and halts for him.
## At Issus Alexander led his line on slowly, with rests, so that no part of the phalanx should surge out of it
## (Arrian, Anabasis 2.10.1 and 2.10.3). That each leader judges by his neighbours is the sim's own reading.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## How far ahead of a neighbour a leader lets himself get before he halts for him.
const HALTS_AHEAD := 2.5 * WorldScaleRef.WU_PER_M
## How near level the neighbour must be for him to go on, and how much nearer he must come to be waited for.
const LEVEL := 0.5 * WorldScaleRef.WU_PER_M
## How far out of its own lane a neighbour may be and still march in the line.
const OUT_OF_LANE := 1.5 * WorldScaleRef.WU_PER_M
## How long he stands for a neighbour who comes no nearer, in seconds, before he goes on without him.
const PATIENCE := 4.0


## One tick of `u` on the march: its leader halts, stands or goes on.
static func step(u: Unit, delta: float, halts_ahead: float = HALTS_AHEAD, level: float = LEVEL,
		patience: float = PATIENCE, out_of_lane: float = OUT_OF_LANE) -> void:
	if u.current_order == null or u.current_order.abreast.is_empty():
		return
	var order: Order = u.current_order
	var halted: bool = stands(u)
	var looks: bool = GuideWheel.left(u) == 0.0 and not u.is_engaged() and to_go(u) > halts_ahead
	var behind: Unit = left_behind(u, level if halted else halts_ahead, level) if looks else null
	if behind == null:
		order.halted_in_line = 0.0
		return
	var lag: float = to_go(behind) - to_go(u)
	if _has_parted(u, behind, out_of_lane) or order.halted_in_line >= patience and not stands(behind) \
			and order.line_lag - lag < level:
		order.abreast = order.abreast.filter(func(uid: int) -> bool: return uid != behind.uid)
		order.halted_in_line = 0.0
	elif halted and order.halted_in_line < patience:
		order.halted_in_line += delta
	else:
		order.halted_in_line = delta
		order.line_lag = lag


## Whether `u` stands for a neighbour in its line.
static func stands(u: Unit) -> bool:
	return u.current_order != null and u.current_order.halted_in_line > 0.0


## The neighbour of `u` who is farther behind it than `by`, or null. He has as much farther to go to his
## own place as he is behind. For one who has himself halted in line, `u` halts at `level` already.
static func left_behind(u: Unit, by: float, level: float = LEVEL) -> Unit:
	for m: Unit in neighbours(u):
		var lag: float = to_go(m) - to_go(u)
		# One farther behind than he is off to the side is no longer beside it: the line parted there, as at a ford.
		if lag > (minf(by, level) if stands(m) else by) and lag < _across(u, m):
			return m
	return null


## Those who march next to `u` in its line, one on either side at most.
static func neighbours(u: Unit) -> Array:
	var next: Dictionary = {}   # by side, -1 or 1
	for node in u.get_tree().get_nodes_in_group("units"):
		var m: Unit = node as Unit
		if m == null or m == u or not u.current_order.abreast.has(m.uid) or not m.has_move_target \
				or m.is_engaged() or m.current_order == null or not m.current_order.abreast.has(u.uid):
			continue
		var off: Vector2 = _place(m) - _place(u)
		var way: Vector2 = (_place(u) - u.position).normalized()
		var side: float = signf(off.cross(way))
		if absf(off.dot(way)) < absf(off.cross(way)) \
				and (not next.has(side) or _across(u, m) < _across(u, next[side])):   # beside it, and the nearest
			next[side] = m
	return next.values()


## Whether `m`, left behind by `u`, goes round something, by a way with a turn in it or off its own lane. The
## line parts there for the rest of the march: to stand beside it would bar its way.
static func _has_parted(u: Unit, m: Unit, out_of_lane: float) -> bool:
	return m.marches_on_guide() and not GuideWay.on_last_leg(m) \
			or absf((_place(m) - m.position).cross((_place(u) - u.position).normalized())) > out_of_lane


## How far `u` has still to go to its place in the line, by every leg it was given.
static func to_go(u: Unit) -> float:
	var far: float = u.position.distance_to(u.move_target)
	var legs: PackedVector2Array = [u.move_target] + u.queued_move_points()
	for i in range(1, legs.size()):
		far += legs[i - 1].distance_to(legs[i])
	return far


## Where `u` comes to stand in the end.
static func _place(u: Unit) -> Vector2:
	return ([u.move_target] + u.queued_move_points())[-1]


## How far apart `u` and `m` stand in the line, across the way `u` goes.
static func _across(u: Unit, m: Unit) -> float:
	return absf((_place(m) - _place(u)).cross((_place(u) - u.position).normalized()))
