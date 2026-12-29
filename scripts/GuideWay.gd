class_name GuideWay
extends RefCounted
## The way the guide of a block whose men keep on each other leads it to a mark, past rock, deep water
## and friends who stand in between (Unit.guide_way): the shortest that leaves the block the room its
## front needs, as the guide of any marching block looks for it (WaysPast, RouteRoundBoxes). He walks
## it leg by leg, and the men follow him. He looks again where he comes to a turn and the leg after it is not open
## straight on from there, and where he finds the leg before him closed.

## The default for Unit.guide_goes_on_at.
const GOES_ON_AT := 0.25


## One tick of `unit`'s guide on his march: looks for his way if he has none to the mark he is sent to,
## goes on past the turn he has come to once his men are up, and looks again if his leg has closed.
## While the block wheels he sees to that.
static func step(unit: Unit, delta: float) -> void:
	if unit._order_response_timer > 0.0 or GuideWheel.left(unit) != 0.0:
		return
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	unit._stepped_off = unit._stepped_off or unit._sim_body_vel[guide].length() \
			> maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR) * delta
	var fresh: bool = unit.guide_way.is_empty() or unit.guide_way_to != unit.move_target
	var turns: bool = not fresh and not on_last_leg(unit) and SoldierKeepingGuide.stands_at_end(unit,
			guide, delta) and come_up(unit)
	if turns and _waits_to_turn(unit):
		turns = false
		unit.guide_aside = 0.0   # his men, who turned about to give room, look to their front again
	if turns and (KeptWay.is_open(ways(unit), unit.guide_way[0], unit.guide_way.slice(1, 2)) or _wheels_on(unit)):
		unit.guide_way = unit.guide_way.slice(1)
	elif fresh or turns or not _open(unit):
		var way: PackedVector2Array = GuideGap.look(unit, middle(unit))
		# He stays on the leg he is on unless the new one leads elsewhere.
		if fresh or way.size() != unit.guide_way.size() \
				or way[0].distance_to(unit.guide_way[0]) > unit.guide_reach():
			unit.guide_way = way
			unit.guide_way_to = unit.move_target
			unit._kept_way["points"] = way   # what he waits his turn at a ford by (FordTurn.ahead)
	var back: Vector2 = FordTurn.leg_back(unit)
	if back.is_finite() and not FordTurn.on_leg_back(unit):
		unit.guide_way = PackedVector2Array([back]) + unit.guide_way


## Whether `unit` goes on by the turn it has come to though the leg after it is shut from there: its wheel onto that
## leg brings it to where it is open, which is what the turn was laid out for (GapTurns). Not if its guide, who looks
## again, finds a way of fewer turns that it can go off on. For one of as many turns he does not leave it: two such
## ways could each look the better from the other's turn.
static func _wheels_on(unit: Unit) -> bool:
	var at: Vector2 = middle(unit)
	var half: Vector2 = NarrowWay.extents(unit, 0)
	var past: RouteRoundBoxes = ways(unit)
	past.ends_at = unit.guide_way[-1]
	if not GapTurns.wheels_off(unit, past, at, unit.guide_way[1], half):
		return false
	if unit.guide_way.size() < 3:
		return true   # no turn is left to be spared
	var kept: Dictionary = unit._kept_way
	var other: PackedVector2Array = GuideGap.look(unit, at)
	past.ends_at = Vector2.INF if other.is_empty() else other[-1]
	var fewer: bool = not other.is_empty() and other.size() < unit.guide_way.size() - 1 \
			and GapTurns.goes_off(unit, past, at, other[0], half)
	unit._kept_way = kept
	return not fewer


## Whether `unit` waits its turn at a ford too near it to wheel onto its next leg: that would carry it back into the
## room it left a friend to come out by.
static func _waits_to_turn(unit: Unit) -> bool:
	return FordTurn.stands_by(unit, unit.move_target)


## The point the block's centre goes to on the leg `unit`'s guide walks now.
static func mark(unit: Unit) -> Vector2:
	return unit.move_target if unit.guide_way.is_empty() or unit.guide_way_to != unit.move_target \
			else unit.guide_way[0]


## Where the block's centre comes to at the end of the way its guide walks.
static func end(unit: Unit) -> Vector2:
	return unit.move_target if unit.guide_way.is_empty() or unit.guide_way_to != unit.move_target \
			else unit.guide_way[-1]


## Whether `unit`'s guide has the last leg of his way before him.
static func on_last_leg(unit: Unit) -> bool:
	return unit.guide_way.size() < 2 or unit.guide_way_to != unit.move_target


## Whether the leg he is on is open still. One that ends on ground friends have come to stand on is not.
static func _open(unit: Unit) -> bool:
	var past: RouteRoundBoxes = ways(unit)
	return KeptWay.is_open(past, middle(unit), unit.guide_way.slice(0, 1)) \
			and not past.boxes.any(func(b: KeepOffBox) -> bool: return b.holds(unit.guide_way[0]))


## Whether `unit`'s men have come up on its guide, who stands: none of them moves faster than at
## Unit.guide_goes_on_at of a walk. One held up by others does not keep the block waiting.
static func come_up(unit: Unit) -> bool:
	var still: float = unit.walk_speed * unit.guide_goes_on_at
	return Array(unit._sim_body_vel).all(func(v: Vector2) -> bool: return v.length() <= still)


## Where the middle of the block comes to stand, once its men are up, by where its guide is now.
static func middle(unit: Unit) -> Vector2:
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	return unit._sim_soldier_pos[guide] - unit._guide_post(guide)


## The ways open to `unit` past the standing friends, the rock and deep water, on the room of its front.
static func ways(unit: Unit) -> RouteRoundBoxes:
	return WaysPast.lay(unit, GuideGap.friends(unit), GuideGap.files(unit))[0]


## Whether `unit`, holding to form its ranks before a march, is to wheel onto its way behind its guide
## once he steps off: it does not turn on its places before that.
static func wheel_to_come(unit: Unit) -> bool:
	return unit.guide_wheels and unit.can_keep_relationally() and Unit._marching_mode(unit.order_mode) \
			and not unit._formation_mirror_x and (not GuideFlank.stands_turned(unit) or GuideFlank.goes_as_turned(unit))
