class_name GapPassage
extends RefCounted
## When the outer files of a marching block fall back and come up again (FilesFallBack), on the word of the
## guide who chose the way (NarrowWay): they fall back as the gap comes near, in time for the men to be
## in their places before its front rank is in it, and come up once the last rank is out of it and no
## other is close ahead. While they do, the block goes at a walk, so that the men step out and close up on
## men who walk, and it does not go into the gap before they have fallen back.


## Tend it on the march of `unit` through `points`, past the friends' ground and the rock (`boxes`).
static func tend(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox]) -> void:
	if unit.couple_transit_active(unit.soldiers) or unit.is_engaged() or unit.is_maneuver_turning():
		return   # one drill at a time, and none in a fight
	if unit._coming_up_from > 0:
		done(unit)
	var on: int = unit.formation_files(unit.soldiers)
	var to: int = unit._kept_way.get("files", 0)
	if to > 0 and to < on and not points.is_empty():
		if FilesFallBack.can(unit) and _tight(unit, points, boxes, on, 0.0) < INF:
			FilesFallBack.fall_back(unit)
	elif not unit._fronts_before.is_empty() and (to == 0 or to == on) \
			and unit._current_speed <= unit.walk_speed + Unit.ARRIVE_SPEED_EPSILON \
			and _room_to_come_up(unit, points, boxes, on):
		unit._kept_way = {}   # on its wider front he looks for his way afresh
		FilesFallBack.come_up(unit)


## Tend it where no friends stand in the way of `unit`: its files come up as soon as there is room, where it
## stands, its march over, or on its way to `to`.
static func tend_clear(unit: Unit, to: Vector2 = Vector2.INF) -> void:
	if unit._fronts_before.is_empty() and unit._coming_up_from == 0:
		return
	var points := PackedVector2Array()
	if to.is_finite():
		points = WaysPast.lay(unit, [] as Array[Unit], 0)[0].find(unit.position, to)
		points = PackedVector2Array([to]) if points.is_empty() else points
	unit._kept_way = {"points": points}   # what its pace is read against
	tend(unit, points, WaysPast.ground_about(unit))


## The files that came up stand on their places: they are the block's files again like any others.
static func done(unit: Unit) -> void:
	for i in range(unit._sim_soldier_fell_back.size()):
		unit._sim_soldier_fell_back[i] &= (1 << unit._fronts_before.size()) - 1
	unit._coming_up_from = 0
	if unit._fronts_before.is_empty():
		unit._sim_soldier_fell_back = PackedByteArray()


## Whether the files of `unit`, on a front of `on`, have room to come up: none of the ground beside it, from
## its front rank to its last, is a friend's or rock, for they step out where they are and go up there;
## and on the march (`points`), none close ahead leaves it less room than its wider front needs.
static func _room_to_come_up(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox],
		on: int) -> bool:
	var wide: int = unit._fronts_before[-1]
	var half := Vector2(NarrowWay.extents(unit, wide).x, NarrowWay.extents(unit, on).y) \
			+ Vector2.ONE * unit.soldier_body_radius()
	var aside: float = 0.0 if FilesLostPlaces.lost(unit) \
			else FilesFallBack.aside(wide, on) * unit.file_pitch_wu()   # more may come up on one flank
	var ground := Transform2D(unit.soldier_block_world_angle(), unit.position) \
			* (Transform2D(0.0, Vector2(aside, 0.0)) * PackedVector2Array([-half,
			Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]))
	return not boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(ground)) \
			and (points.is_empty() or _tight(unit, points, boxes, wide,
			NarrowWay.extents(unit, on).y, aside) == INF)


## Where on its way the friends and the rock leave less room than a front of `files` needs, looking from
## `behind` its centre to as far ahead as it needs to fall back in time; INF where nowhere does. `more` is
## room it needs besides.
static func _tight(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], files: int,
		behind: float, more: float = 0.0) -> float:
	var room: float = NarrowWay.extents(unit, files).x + unit.soldier_body_radius() + more
	return NarrowWay.tight_at(unit, points, boxes, room, behind, _drill_ground(unit, files))


## The ground `unit` needs ahead of its centre for a front of `files` to fall back before its first rank
## is in the gap: half its depth once they have, and the depth they add.
static func _drill_ground(unit: Unit, files: int) -> float:
	var deep: float = NarrowWay.extents(unit, FilesFallBack.middle(files)).y
	return deep + 2.0 * (deep - NarrowWay.extents(unit, files).y)


## The pace `unit` can keep, at most `wanted`: a walk while its files change places, and as soon as there is
## room for them to come up; and none into the gap before they have fallen back.
static func pace(unit: Unit, wanted: float) -> float:
	var changing: bool = unit.couple_transit_active(unit.soldiers)
	if unit._fronts_before.is_empty():
		return minf(wanted, unit.walk_speed) if changing and unit._coming_up_from > 0 else wanted
	var points: PackedVector2Array = unit._kept_way.get("points", PackedVector2Array())
	var boxes: Array[KeepOffBox] = WaysPast.ground_about(unit)
	var out: float = wanted
	if changing or _room_to_come_up(unit, points, boxes, unit.formation_files(unit.soldiers)):
		out = minf(out, unit.walk_speed)
	if changing and unit._coming_up_from == 0:
		var room: float = _tight(unit, points, boxes, unit._fronts_before[-1], 0.0) \
				- NarrowWay.extents(unit, 0).y - unit.soldier_body_radius()
		if is_finite(room) and unit.arrival_brake_rate() > 0.0:
			out = minf(out, sqrt(2.0 * unit.arrival_brake_rate() * maxf(0.0, room)))
	return out
