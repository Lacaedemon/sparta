class_name FollowsInReserve
extends RefCounted
## Whom each unit the general holds back follows, and how. He tells its officer one of the units in
## line, and from then on the officer keeps his place behind that unit by his own eyes, as men follow
## their file leader: he needs no fresh word each time the line goes on. He is told another only when
## the one he follows has fallen, run, or left the line.
##
## His place is measured from the unit he follows, along the way it faced as he was first told: behind
## it, and as far to its side as he stood. The way does not turn with that unit, so one that swings
## round to meet a foe at its side does not swing the reserve out across the field after it.
##
## A unit of a rear line (Unit.line_index) keeps the distance its line stood at, if that is further, so
## the lines of an army go on one behind the other with the ground between them that they began with.
##
## A foot officer follows foot while there is any in line, since he could not keep up with horse. One of a
## rear line follows no archers either while there are others, since archers go out before a line and back.

const DIRECTIVE := "follow"
## The room between the rear of the unit in front and the first rank behind it, where the two blocks are
## so deep that the distance behind (General.RESERVE_TRAIL_DISTANCE) would set one in the other.
const ROOM: float = 1.0 * WorldScaleRef.WU_PER_M
const WorldScaleRef = preload("res://scripts/WorldScale.gd")

var told: Dictionary = {}   # uid -> the directive its officer was given


## {uid: directive} for the units of `reserve`, of whom each follows one of those of `line` who stand,
## `behind` it, or with `room` between the two blocks where that is further. With nobody left to
## follow, each holds the ground it is on.
func directives(reserve: Array, line: Array, behind: float, room: float = ROOM) -> Dictionary:
	var out: Dictionary = {}
	var standing: Array = LineOfFoes.standing(line)
	for u: Unit in reserve:
		var before: Dictionary = told.get(u.uid, {})
		if not standing.any(func(o: Unit) -> bool: return o.uid == before.get("ward_uid", -1)):
			var leader: Unit = _nearest(u, standing)
			if leader == null:
				out[u.uid] = _hold(u.position)
				continue
			told[u.uid] = _place_behind(u, leader, before, behind, room)
		out[u.uid] = told[u.uid]
	return out


## What `u`'s officer, told `directive`, does as he sees the unit he follows now: goes to his place by
## it, or stands where he is once it has fallen or run. Any other directive is given back as it is.
static func as_seen(u: Unit, directive: Dictionary, all_units: Array) -> Dictionary:
	if directive.get("type", "") != DIRECTIVE:
		return directive
	for o: Unit in LineOfFoes.standing(all_units):
		if o.uid == int(directive["ward_uid"]):
			return directive.merged(
					_hold(o.position + Vector2(directive["from_x"], directive["from_y"])), true)
	return directive.merged(_hold(u.position), true)


## Whether `u`, on the march after the unit it follows, goes on to `to` with no new order: its guide only
## keeps his eye on his man. Not where the way there asks for a drill of its own (UnitManeuver.drill_for),
## a turn about or a side-step, which has to be ordered.
static func goes_on(u: Unit, to: Vector2) -> bool:
	var leg: Order = u.active_leaf()   # the march itself, once the ranks have dressed for it
	if leg == null or leg.type != Order.Type.MOVE or u.current_order.type != Order.Type.MOVE \
			or not u.has_move_target or u.target_enemy != null or u.is_engaged() \
			or UnitManeuver.drill_for(u, to - u.position) != UnitManeuver.Drill.MARCH:
		return false
	u.move_target = to
	leg.target_pos = to
	u.current_order.target_pos = to
	return true


static func _hold(at: Vector2) -> Dictionary:
	return {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": at.x, "y": at.y}


## The unit of `standing` nearest `u`: of the foot, for a foot unit, while there is any, and for one of a
## rear line not of the archers.
static func _nearest(u: Unit, standing: Array) -> Unit:
	var fit: Array = standing
	for unfit: Callable in [func(o: Unit) -> bool: return o.is_cavalry and not u.is_cavalry,
			func(o: Unit) -> bool: return o.is_ranged and u.line_index > 0]:
		var others: Array = fit.filter(func(o: Unit) -> bool: return not unfit.call(o))
		fit = fit if others.is_empty() else others
	var best: Unit = null
	for o: Unit in fit:
		if best == null or u.position.distance_squared_to(o.position) \
				< u.position.distance_squared_to(best.position):
			best = o
	return best


static func _place_behind(u: Unit, leader: Unit, before: Dictionary, behind: float,
		room: float) -> Dictionary:
	var ahead := Vector2(before.get("ahead_x", leader.facing.x), before.get("ahead_y", leader.facing.y))
	var right := Vector2(-ahead.y, ahead.x)
	if u.line_index > leader.line_index:
		behind = maxf(behind, (leader.position - u.position).dot(ahead))
	return place(u, leader, ahead, (u.position - leader.position).dot(right), behind, room)


## The directive that keeps `u` `behind` `leader`, which goes `ahead`, and `aside` to its right.
static func place(u: Unit, leader: Unit, ahead: Vector2, aside: float, behind: float,
		room: float = ROOM) -> Dictionary:
	var own: Vector2 = u.tier_half_extents()
	var his: Vector2 = leader.tier_half_extents()
	if absf(aside) < own.x + his.x:
		behind = maxf(behind, own.y + his.y + room)
	var from: Vector2 = Vector2(-ahead.y, ahead.x) * aside - ahead * behind
	return {"type": DIRECTIVE, "ward_uid": leader.uid, "from_x": from.x, "from_y": from.y,
			"ahead_x": ahead.x, "ahead_y": ahead.y}
