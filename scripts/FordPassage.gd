class_name FordPassage
extends RefCounted
## How a block goes over a river too deep to wade where it stands. Its guide leads it by the shortest way
## with a ford in it, as he leads it past friends (MarchRoundFriends), and where the ford is narrower than
## its front its outer files fall back behind (GapPassage). Nothing here acts with no such water.


## The deep water `unit`'s men must keep out of.
static func water(unit: Unit) -> Array[Rect2]:
	var field: PathField = PathField.for_unit(unit)
	return field.closed_water if field != null else ([] as Array[Rect2])


## Whether deep water lies across the straight way of `unit` to `to`, for the front it is on.
static func bars(unit: Unit, to: Vector2) -> bool:
	var deep: Array[Rect2] = _near(unit, to)
	if deep.is_empty():
		return false
	var room: float = WaysPast.ways(unit, unit._far_tier_half_extents()).room_on(unit.position, to)
	return deep.any(func(r: Rect2) -> bool: return KeepOffBox.new(r, 0.0).across(unit.position, to, room))


## The deep water `unit` comes anywhere near on its straight way to `to`.
static func _near(unit: Unit, to: Vector2) -> Array[Rect2]:
	var most: float = unit._far_tier_half_extents().length() + 2.0 * unit.soldier_body_radius()
	return water(unit).filter(func(r: Rect2) -> bool: return PathField.segment_intersects_rect(unit.position, to, r.grow(most)))


## Whether `unit` has a ford to go over on its way to `to`, or its files are fallen back for one it is in.
static func going_over(unit: Unit, to: Vector2) -> bool:
	return not water(unit).is_empty() and (NarrowWay.passing(unit) or bars(unit, to))


## Whether a man of `unit` is between the deep on either side of a ford: no file comes up till he is over.
static func in_ford(unit: Unit) -> bool:
	var field: PathField = PathField.for_unit(unit)
	return field != null and field.crossings.any(func(c: Dictionary) -> bool: return stands_in(unit, c))


static func stands_in(unit: Unit, ford: Dictionary) -> bool:
	return Array(unit._sim_soldier_pos).any(func(p: Vector2) -> bool: return ford["ford"].has_point(p))


## Lay the rock, the deep water and the fords for `unit` among the `ways` open to it.
static func add_ground(unit: Unit, ways: RouteRoundBoxes) -> void:
	var field: PathField = PathField.for_unit(unit)
	if field == null:
		return
	for rect in field.solid_rects:
		ways.add(rect, 0.0)
	for rect in field.closed_water:
		ways.water.append(ways.add(rect, 0.0))
	ways.crossings = field.crossings
	ways.spare = 2.0 * unit.soldier_body_radius()   # a man's breadth on either side


## Whether `unit` is going at a foe with deep water between them.
static func chasing_over(unit: Unit) -> bool:
	return is_instance_valid(unit.target_enemy) and bars(unit, unit.target_enemy.position)


## The point `unit`, under no order to march, heads for on its way over to `to`; Vector2.INF with no
## way there. Its files fall back only for a foe, whom it goes at till it reaches him. Its guide keeps to
## the way he found, or to there being none, till `to` has moved by over `strays`, a share of how far it is.
static func way(unit: Unit, to: Vector2, strays: float = 0.1) -> Vector2:
	var seen: PackedVector2Array = unit._kept_way.get("seen", PackedVector2Array())
	if not seen.is_empty() and seen[0].distance_to(to) <= strays * unit.position.distance_to(to):
		to = seen[0]
		if unit._kept_way["points"].is_empty() and unit._kept_way["friends"].is_empty():
			return Vector2.INF
	return MarchRoundFriends.way(unit, to, true, chasing_over(unit))[1]


## Whether `unit`, on the march or going at a foe, has a ford to go over or deep water before it: each man
## then finds his own footing, so its men are out however far the enemy is (Battle._tick_tier_transitions).
static func needs_its_men(unit: Unit) -> bool:
	return not water(unit).is_empty() and (unit.has_move_target and (going_over(unit, unit.move_target)
			or not FordTurn.ahead(unit).is_empty()) or chasing_over(unit))


## The fold of the ranks of `unit` as it goes over water: none, since it squares them first (make_ready); but one
## that goes by its flank keeps in column where a ford is as wide, and one marching clear of water keeps its own.
static func fold(unit: Unit) -> float:
	if water(unit).is_empty() or unit.has_move_target and _near(unit, unit.move_target).is_empty() or absf(cos(unit._formation_angle)) < 0.01 \
			and PathField.for_unit(unit).crossings.any(func(c: Dictionary) -> bool:
			return absf(c["near"].direction_to(c["far"]).cross(c["ford"].size)) \
					>= 2.0 * unit._formation_local_half_extents().y + 6.0 * unit.soldier_body_radius()):
		return unit._formation_angle
	return 0.0


## Out of the fight `unit` squares its ranks (fold), tells off its files anew and drops the front it was to keep.
## Its men may stand turned by any angle after a fight, where each turned to his foe. The ranks and files are told
## off for the whole turns to a flank or about nearest to that, so that each man steps into the place by him:
## told off for none, one who stood turned to a flank would run along the block to his old file, all of them at once.
static func make_ready(unit: Unit) -> void:
	if absf(wrapf(unit._formation_angle - fold(unit), -PI, PI)) > 0.01 \
			and not unit._in_enemy_contact and not unit.is_engaged():
		var turned: float = snappedf(wrapf(unit._formation_angle, -PI, PI), PI * 0.5)
		if turned != 0.0:
			unit._formation_angle = turned
		unit.reform_ranks(true, false, true)
		if unit.current_order != null:
			unit.current_order.pivot_return_angle = 0.0
	unit.march_front = Vector2.ZERO
	unit._bake_formation_mirror()
