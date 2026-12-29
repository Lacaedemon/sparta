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
## The default for Unit.guide_wheel_worth.
const WORTH := 1.0
## The default for Unit.guide_wheel_pace.
const PACE := 0.6
## The default for Unit.guide_haste_pace.
const HASTE_PACE := 0.5


## One tick of `unit`'s guide on his march: gives him the front of a leg he has just taken up, and
## turns him toward it. He gathers his turn and slows it so that the man farthest from him keeps up at
## Unit.guide_wheel_pace of his jog and of what his body can speed up and brake by. Once round, he hands
## the role back to the right (give_to_the_right).
static func step(unit: Unit, delta: float) -> void:
	if not unit.guide_wheels or unit._order_response_timer > 0.0 or unit._coming_up_from > 0:
		return   # nor while files are coming up beside him
	if unit.guide_front_mark != GuideWay.mark(unit):
		if FordTurn.waits_for(unit, unit.move_target) != null:
			if FordTurn.on_leg_back(unit):   # to give room, its men go back with its front kept, turned about if it is far
				GuideFlank.take_up(unit, GuideWay.mark(unit) - unit.position)
			return   # nor does it wheel before its turn at a ford
		if unit.couple_transit_active(unit.soldiers):
			return   # nor while its files fall back: they are to swing in the places they are on their way to
		_take_up_leg(unit)
	var turn: float = left(unit)
	if turn == 0.0 or GuideFlank.turning(unit):
		return   # nor before his men, turned aside (GuideFlank), look to their front again
	var arm: float = WheelRoom.reach(unit._sim_soldier_pos,
			unit._sim_soldier_pos[SoldierKeepingGuide.guide_of(unit)])
	var share: float = unit.guide_wheel_pace
	unit._guide_turn_rate = Unit.bounded_turn_step(unit._guide_turn_rate, turn,
			minf(Unit.TURN_RATE, unit.bounded_turn_rate(arm) * unit.formation_speed_factor() * share),
			unit.bounded_turn_accel(arm) * share, delta)
	if absf(turn) <= maxf(absf(unit._guide_turn_rate) * delta, 1e-4):
		unit.facing = unit.guide_front
		unit._guide_turn_rate = 0.0
		unit.guide_awaits_right = true
		var way: Vector2 = unit.guide_front_mark - unit.position
		if absf(unit.facing.angle_to(way)) > PI * 0.25:   # it goes on from here by the flank (FrontThatFits)
			GuideFlank.take_up(unit, way)
	else:
		unit.facing = unit.facing.rotated(unit._guide_turn_rate * delta)


## Whether `unit`'s guide has still to give the front of the leg he walks, and it lies off the one it has.
static func is_due(unit: Unit) -> bool:
	return unit.guide_wheels and unit.guide_front_mark != GuideWay.mark(unit) \
			and absf(unit.facing.angle_to(GuideWay.mark(unit) - unit.position)) > unit.guide_wheel_least


## How far `unit`'s guide has still to turn (radians, signed) onto the front of the leg he walks.
static func left(unit: Unit) -> float:
	if unit.guide_front_mark != GuideWay.mark(unit) or not unit.has_move_target:
		return 0.0
	return unit.facing.angle_to(unit.guide_front)


## How fast `unit`'s guide is turning it (radians a second, signed): not at all, once it is on the front it wheels to.
static func rate(unit: Unit) -> float:
	return unit._guide_turn_rate if unit.marches_on_guide() and left(unit) != 0.0 and not GuideFlank.turning(unit) else 0.0


## Whether the block wheels between a leg of its route ending at `from` and the next, ending at `to`.
static func wheels_between(unit: Unit, from: Vector2, to: Vector2) -> bool:
	var front: Vector2 = unit.facing.rotated(left(unit))
	return unit.guide_wheels and absf(front.angle_to(to - from)) > unit.guide_wheel_least


## Which way each of `unit`'s first `n` men faces this tick: the guide the unit's front, and every
## other man as the man he keeps on faced last tick.
static func facings(unit: Unit, n: int) -> PackedVector2Array:
	var was: PackedVector2Array = GuideFlank.fronts(unit).slice(0, n)
	var out: PackedVector2Array = unit.soldier_world_facings(n)
	if was == out:
		return out
	var k: Dictionary = SoldierKeepingPlan.of(unit, n)
	for i in range(n):
		var on: int = SoldierKeepingPlan.keeps_on(i, k["leaders"], k["dressers"])
		if on != SoldierKeepingPlan.NONE and not was[on].is_zero_approx():
			out[i] = was[on]
	return out


## The front, now `front`, on which the way `to_mark` of a man whose post lies `across` the block's centre line runs
## straight ahead of him, his block going by `way`. That is square to the way where he stands nearer the mark than that,
## or would have to turn past the rear for it: he would wheel the long way round, on the wrong man.
static func straight_ahead(front: Vector2, way: Vector2, to_mark: Vector2, across: float) -> Vector2:
	if absf(across) >= to_mark.length():
		return way.normalized()
	var ahead: Vector2 = to_mark.rotated(asin(across / to_mark.length())).normalized()
	return ahead if front.angle_to(ahead) * front.angle_to(way) > 0.0 else way.normalized()


## Whether `way` is long enough for the block, of extents `half`, to be worth a wheel (Unit.guide_wheel_worth).
static func is_worth_it(unit: Unit, way: Vector2, half: Vector2) -> bool:
	return way.length() > unit.guide_wheel_worth * 2.0 * unit.corner_clearance(half)


## Gives the front of the leg to `unit`'s mark: the one on which the guide's own way there runs
## straight ahead of him. The front stands for a leg too short to be worth a wheel
## (Unit.guide_wheel_worth), unless others leave no room to go aslant, or a turn of less than
## guide_wheel_least. The guide of a wheel is the leader
## of the file on the side it turns to (GuideFlank.wheels_on_the_right). With no room to wheel (WheelRoom) he gives none yet. Where the
## front stands, the men go aslant, or by the flank (GuideFlank).
static func _take_up_leg(unit: Unit) -> void:
	var mark: Vector2 = GuideWay.mark(unit)
	var way: Vector2 = mark - unit.position
	var turn: float = unit.facing.angle_to(way)
	var front: Vector2 = unit.facing
	var half: Vector2 = GuideFlank.along(unit, NarrowWay.extents(unit, 0))   # as he laid the way by (GapTurns)
	var worth_it: bool = is_worth_it(unit, way, half)
	var ways: RouteRoundBoxes = GuideWay.ways(unit)
	ways.ends_at = GuideWay.end(unit)
	var fit: Vector2 = FrontThatFits.on_leg(unit, ways, unit.position, mark, unit.facing, half)
	var by_flank: bool = worth_it and fit != unit.position.direction_to(mark)
	if not (by_flank and fit == unit.facing) and (absf(turn) > unit.guide_wheel_least and worth_it \
			or GuideFlank.must_wheel(ways.boxes, unit.position, mark, unit.facing, half, unit.soldier_body_radius())):
		var on_right: bool = GuideFlank.wheels_on_the_right(unit, unit.facing.angle_to(fit) if by_flank else turn)
		var guide: int = SoldierKeepingGuide.leads_from(unit, on_right)
		# On so short a leg he squares it to the way: to make up what the wheel carries it aside by, he would turn
		# far past that. On a longer one, on a front f his post lies across the block's centre line by `across`, so
		# his way there runs straight ahead when the mark lies that far off to his other side.
		front = way.normalized()
		var across: float = unit._guide_post(guide).dot(SoldierFollow.right_of(unit.facing))
		var to_mark: Vector2 = mark - unit._sim_soldier_pos[guide]
		if by_flank:
			front = fit
		elif worth_it:
			front = straight_ahead(unit.facing, way, to_mark, across)
		if not WheelRoom.has(unit, guide, unit.facing.angle_to(front), mark):
			GuideFlank.take_up(unit, way)
			return
		unit.guide_aside = 0.0
		if by_flank:
			unit.guide_aside_mark = Vector2.INF   # they turn to it once the block has wheeled (step)
		SoldierKeepingGuide.lead_from(unit, on_right)
	else:
		GuideFlank.take_up(unit, way)
	unit.guide_front = front
	unit.guide_front_mark = mark
