class_name GuideWheel
extends RefCounted
## A block marching on its guide wheels onto the way it is to go before it steps off
## (Unit.guide_wheels). The leader of the file on the side it turns to stands and turns, as the man
## the wheel is made on; every other man takes his front from the man he keeps on, as he saw him
## last tick (facings), and keeps his station on him as he swings round (SoldierKeeping). So the
## block wheels because its men keep on each other, and nobody is told where to stand.
## The front is given once a leg, as the guide takes it up.

## The default for Unit.guide_wheel_least.
const LEAST := deg_to_rad(3.0)
## The default for Unit.guide_wheel_pace.
const PACE := 0.6


## One tick of `unit`'s guide on his march: gives him the front of a leg he has just taken up, and
## turns him toward it. He gathers his turn and slows it so that the man farthest from him keeps up at
## Unit.guide_wheel_pace of his jog and of what his body can speed up and brake by. When the wheel is done he hands the role back to the right (give_to_the_right).
static func step(unit: Unit, delta: float) -> void:
	if not unit.guide_wheels or unit._order_response_timer > 0.0:
		return
	if unit.guide_front_mark != unit.move_target:
		_take_up_leg(unit)
	var turn: float = left(unit)
	if turn == 0.0:
		return
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	var arm: float = 0.0
	for pos in unit._sim_soldier_pos:
		arm = maxf(arm, pos.distance_to(unit._sim_soldier_pos[guide]))
	var share: float = unit.guide_wheel_pace
	unit._guide_turn_rate = Unit.bounded_turn_step(unit._guide_turn_rate, turn,
			minf(Unit.TURN_RATE, unit.bounded_turn_rate(arm) * unit.formation_speed_factor() * share),
			unit.bounded_turn_accel(arm) * share, delta)
	if absf(turn) <= maxf(absf(unit._guide_turn_rate) * delta, 1e-4):
		unit.facing = unit.guide_front
		unit._guide_turn_rate = 0.0
		unit.guide_awaits_right = true
	else:
		unit.facing = unit.facing.rotated(unit._guide_turn_rate * delta)


## How far `unit`'s guide has still to turn (radians, signed) onto the front of the leg he walks.
static func left(unit: Unit) -> float:
	if unit.guide_front_mark != unit.move_target or not unit.has_move_target:
		return 0.0
	return unit.facing.angle_to(unit.guide_front)


## Whether the block wheels between a leg of its route ending at `from` and the next, ending at `to`.
static func wheels_between(unit: Unit, from: Vector2, to: Vector2) -> bool:
	var front: Vector2 = unit.facing.rotated(left(unit))
	return unit.guide_wheels and absf(front.angle_to(to - from)) > unit.guide_wheel_least


## Which way each of `unit`'s first `n` men faces this tick: the guide the unit's front, and every
## other man as the man he keeps on faced last tick.
static func facings(unit: Unit, n: int) -> PackedVector2Array:
	var was: PackedVector2Array = unit._sim_soldier_facing.slice(0, n)
	var out: PackedVector2Array = unit.soldier_world_facings(n)
	if was == out:
		return out
	var k: Dictionary = SoldierKeepingPlan.plan(unit._sim_soldier_file.slice(0, n),
			unit.soldier_ranks(n), unit.keep_guide_file)
	for i in range(n):
		var on: int = SoldierKeepingPlan.keeps_on(i, k["leaders"], k["dressers"])
		if on != SoldierKeepingPlan.NONE and not was[on].is_zero_approx():
			out[i] = was[on]
	return out


## Gives the front of the leg to `unit`'s mark: the one on which the guide's own way there runs
## straight ahead of him. The front stands for a mark on the block's own ground
## (Unit._on_own_ground) or a turn of less than guide_wheel_least. The guide of a wheel is the leader
## of the file on the side it turns to.
static func _take_up_leg(unit: Unit) -> void:
	unit.guide_front = unit.facing
	unit.guide_front_mark = unit.move_target
	var way: Vector2 = unit.move_target - unit.position
	if way.is_zero_approx() or unit._on_own_ground(way):
		return
	var turn: float = unit.facing.angle_to(way)
	if absf(turn) <= unit.guide_wheel_least:
		return
	SoldierKeepingGuide.lead_from(unit, turn > 0.0)
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	var post: Vector2 = unit._guide_post(guide)
	# On a front f his post lies across the block's centre line by `across`, so his way there runs
	# straight ahead when the mark lies that far off to his other side.
	var across: float = post.dot(SoldierFollow.right_of(unit.facing))
	var to_mark: Vector2 = unit.move_target - unit._sim_soldier_pos[guide]
	if absf(across) < to_mark.length():
		unit.guide_front = to_mark.rotated(asin(across / to_mark.length())).normalized()
