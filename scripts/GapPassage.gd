class_name GapPassage
extends RefCounted
## When the outer files of a marching block fall back and come up again (FilesFallBack), on the word of the
## guide who chose the way (NarrowWay): they fall back as the gap comes near, in time for the men to be
## in their places before its front rank is in it, and come up once the last rank is out of it and no
## other is close ahead. While they do, the block goes at a walk, and does not go into the gap before
## they have done.


## Tend it on the march of `unit` through `points`, past the friends' ground and the rock (`boxes`).
static func tend(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox]) -> void:
	if unit.couple_transit_active(unit.soldiers) or unit.is_engaged():
		return   # one drill at a time, and none in a fight
	if unit._coming_up_from > 0:
		done(unit)
	var on: int = unit.formation_files(unit.soldiers)
	var to: int = unit._kept_way.get("files", 0)
	if to > 0 and to < on and not points.is_empty():
		if FilesFallBack.can(unit) and _tight(unit, points, boxes, on, 0.0) < INF:
			FilesFallBack.fall_back(unit)
	elif not unit._fronts_before.is_empty() and (to == 0 or to == on) \
			and _room_to_come_up(unit, points, boxes, on):
		unit._kept_way = {}   # on its wider front he looks for his way afresh
		FilesFallBack.come_up(unit)


## Tend it where `unit` stands, its march over: its files come up as soon as there is room.
static func tend_standing(unit: Unit) -> void:
	if unit._fronts_before.is_empty() and unit._coming_up_from == 0:
		return
	unit._kept_way = {}
	var boxes: Array[KeepOffBox] = []
	for f in FriendsGround.standing(unit):
		boxes.append(KeepOffBox.new(f._ground_box, f._grid_angle_at_step))
	tend(unit, PackedVector2Array(), boxes)


## The files that came up stand on their places: they are the block's files again like any others.
static func done(unit: Unit) -> void:
	for i in range(unit._fell_back.size()):
		if unit._fell_back[i] > unit._fronts_before.size():
			unit._fell_back[i] = 0
	unit._coming_up_from = 0
	if unit._fronts_before.is_empty():
		unit._fell_back = PackedByteArray()


## Whether the files of `unit`, on a front of `on`, have room to come up: none of the ground beside it, from
## its front rank to its last, is a friend's or rock, for they step out where they are and go up there;
## and on the march (`points`), none close ahead leaves it less room than its wider front needs.
static func _room_to_come_up(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox],
		on: int) -> bool:
	var wide: int = unit._fronts_before[-1]
	var half := Vector2(NarrowWay.extents(unit, wide).x, NarrowWay.extents(unit, on).y) \
			+ Vector2.ONE * unit.soldier_body_radius()
	var ground := Transform2D(unit.soldier_block_world_angle(), unit.position) * PackedVector2Array([-half,
			Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	return not boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(ground)) \
			and (points.is_empty() or _tight(unit, points, boxes, wide, NarrowWay.extents(unit, on).y) == INF)


## Where on its way the friends and the rock leave less room than a front of `files` needs, looking from
## `behind` its centre to as far ahead as it needs to fall back in time; INF where nowhere does.
static func _tight(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], files: int,
		behind: float) -> float:
	var room: float = NarrowWay.extents(unit, files).x + unit.soldier_body_radius()
	return NarrowWay.tight_at(unit, points, boxes, room, behind, _drill_ground(unit, files))


## The ground `unit` needs ahead of its centre for a front of `files` to fall back before its first rank
## is in the gap: half its depth once they have, and the depth they add.
static func _drill_ground(unit: Unit, files: int) -> float:
	var deep: float = NarrowWay.extents(unit, FilesFallBack.middle(files)).y
	return deep + 2.0 * (deep - NarrowWay.extents(unit, files).y)


## The pace `unit` can keep, at most `wanted`, on its way through `points`: a walk while its files change
## places, and none into the gap before they have.
static func pace(unit: Unit, wanted: float) -> float:
	if unit._fronts_before.is_empty() and unit._coming_up_from == 0 \
			or not unit.couple_transit_active(unit.soldiers):
		return wanted
	return minf(wanted, unit.walk_speed)
