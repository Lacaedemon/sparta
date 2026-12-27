class_name GapPassage
extends RefCounted
## When the outer files of a marching block fall back and come up again (FilesFallBack), on the word of the
## guide who chose the way (NarrowWay): they fall back as the gap comes near, in time for the men to be
## in their places before its front rank is in it, and come up as they leave it (ComingOut), where no
## other is close ahead. While they do, the block walks, so that the men close up on men who walk.


## Tend it on the march of `unit` through `points`, past the friends' ground and the rock (`boxes`).
static func tend(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox]) -> void:
	if unit.couple_transit_active(unit.soldiers) or unit.is_engaged() or unit.is_maneuver_turning():
		return   # one drill at a time, and none in a fight
	if unit._coming_up_from > 0:
		done(unit)
	var on: int = unit.formation_files(unit.soldiers)
	var to: int = unit._kept_way.get("files", 0)
	if to > 0 and to < on and not points.is_empty():
		var way: Vector2 = unit.position.direction_to(points[0])   # those it leaves behind make no gap
		if FilesFallBack.can(unit):
			var first: float = tight(unit, points, boxes.filter(func(b: KeepOffBox) -> bool:
					return not b.behind(unit.position, way)), on, unit.position)
			if first < INF and (_near(unit, first) or _room_behind(unit, on)):
				FilesFallBack.fall_back(unit)
	elif not unit._fronts_before.is_empty() and (to == 0 or to == on) \
			and unit._current_speed <= unit.walk_speed + Unit.ARRIVE_SPEED_EPSILON \
			and ComingOut.has_room(unit, points, boxes, on):
		unit._kept_way = {}   # on its wider front he looks for his way afresh
		FilesFallBack.come_up(unit)


## Whether the ground behind `unit` that its files fall back on, from a front of `files`, is clear of
## friends who stand. Men who fell back among their ranks would stay caught in them, so till it is
## clear the block marches on as it is.
static func _room_behind(unit: Unit, files: int) -> bool:
	var deeper: Vector2 = NarrowWay.extents(unit, FilesFallBack.middle(files))
	var side: Vector2 = unit.facing.orthogonal() * (deeper.x + unit.soldier_body_radius())
	var tail: Vector2 = unit.position - unit.facing * (deeper.y + unit.rank_pitch_wu())
	var ground := PackedVector2Array([unit.position - side, unit.position + side, tail + side, tail - side])
	return not FriendsGround.standing(unit, true).any(func(f: Unit) -> bool:
			return KeepOffBox.new(f._ground_box, f._grid_angle_at_step).overlaps(ground))


## Whether `unit` is so near the gap, `first` ahead of its centre, that it can only just halt before it.
static func _near(unit: Unit, first: float) -> bool:
	var brake: float = unit.arrival_brake_rate()
	var room: float = first - NarrowWay.extents(unit, 0).y - unit.soldier_body_radius()
	return brake <= 0.0 or room <= unit._current_speed * unit._current_speed / (2.0 * brake) + unit.rank_pitch_wu()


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


## Where on its way the friends and the rock leave less room than a front of `files` needs, looking from
## its centre, at `from`, to as far ahead as it needs to fall back in time; INF where nowhere does. `more`
## is room it needs besides, and `drills` how often its files are to change places before the gap.
static func tight(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], files: int,
		from: Vector2, more: float = 0.0, drills: int = 1) -> float:
	var room: float = NarrowWay.extents(unit, files).x + unit.soldier_body_radius() + more
	return NarrowWay.tight_at(unit, points, boxes, room, from, drills * _drill_ground(unit, files))


## The ground `unit` needs ahead of its centre for a front of `files` to fall back before its first rank
## is in the gap: half its depth once they have, and the depth they add.
static func _drill_ground(unit: Unit, files: int) -> float:
	var deep: float = NarrowWay.extents(unit, FilesFallBack.middle(files)).y
	return deep + 2.0 * (deep - NarrowWay.extents(unit, files).y)


## The pace `unit` can keep, at most `wanted`: a walk while its files change places, and as soon as there is
## room for them to come up; and none into the gap before they have fallen back and, past friends, all
## are behind its front, or men who trail wide as the block turns in would be caught behind the friends'
## corner. While they come up it goes no way but ahead: one that stepped aside to `to` would shoulder its
## last men, still in the gap, into the friends beside them.
static func pace(unit: Unit, to: Vector2, wanted: float) -> float:
	var changing: bool = unit.couple_transit_active(unit.soldiers)
	if changing and unit._coming_up_from > 0 and (unit.facing.dot(to - unit.position) < 0.0
			or absf(unit.facing.cross(to - unit.position)) > unit.soldier_body_radius()):
		return 0.0
	if unit._fronts_before.is_empty():
		return minf(wanted, unit.walk_speed) if changing and unit._coming_up_from > 0 else wanted
	var points: PackedVector2Array = unit._kept_way.get("points", PackedVector2Array())
	var boxes: Array[KeepOffBox] = WaysPast.ground_about(unit)
	var out: float = minf(wanted, unit.walk_speed) if changing or ComingOut.has_room(unit, points, boxes,
			unit.formation_files(unit.soldiers)) else wanted
	var led: bool = unit._kept_way.has("aim")   # he keeps to a line past friends (KeptWay.still)
	if unit._coming_up_from == 0 and (changing or led and not FilesLostPlaces.in_column(unit)):
		var first: float = tight(unit, points, boxes, unit._fronts_before[-1], unit.position)
		var room: float = first - NarrowWay.extents(unit, 0).y - unit.soldier_body_radius()
		if (changing or first > 0.0) and is_finite(room) and unit.arrival_brake_rate() > 0.0:
			out = minf(out, sqrt(2.0 * unit.arrival_brake_rate() * maxf(0.0, room)))
	return out
