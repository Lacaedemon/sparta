class_name ComingOut
extends RefCounted
## How the files of a block that fell back to pass a gap (FilesFallBack) come out of it. Its front need go no
## further than leaves the men who follow room to step out behind its own last rank: each walks up his
## lane till he is past the friends or the rock beside him, steps out, and goes up on the flank
## (FallBackLanes). Xenophon has the companies come up as the wings draw apart (Anabasis 3.4.22), and does
## not tell how each man went: that is the sim's own reading.


## Whether the files of `unit`, on a front of `on`, have room to come up: none of the ground its wider front
## will stand on, nor that of the rank behind it where they step out, is a friend's or rock (`boxes`). Those
## who lost their places go straight to new ones from where they are, so they need it all the way back. On
## the march (`points`), no gap close ahead of where it stands or will stand leaves it less room than its wider front
## needs, so that it has the ground to come up and fall back again in good time, but where its way is open on that front all the same, its
## mark lying near them. In a ford they wait for the last man to be over, and a column it has strung
## out closes up first where its march ends (closed_up).
static func has_room(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], on: int) -> bool:
	if FordPassage.in_ford(unit) or points.is_empty() and not closed_up(unit):
		return false
	var wide: int = unit._fronts_before[-1]
	var lost: bool = FilesLostPlaces.lost(unit)
	# Nor do men who keep on each other step out beside those still in the gap.
	var whole: bool = lost or unit.can_keep_relationally()
	if not _open_at(unit, unit.position, boxes, on, lost, whole):
		return false
	if whole and not lost and _behind_them(unit, boxes):
		return false
	# The centre of the wider front: in line with the front rank, or, formed afresh, where it is.
	var aside: float = _aside(unit, on, lost)
	var up: float = 0.0 if lost else NarrowWay.extents(unit, wide).y - NarrowWay.extents(unit, on).y
	var from: Vector2 = Transform2D(unit.soldier_block_world_angle(), unit.position) * Vector2(aside, up)
	return points.is_empty() or WaysPast.open(unit, wide, from, points) \
			or [unit.position, from].all(func(at: Vector2) -> bool:
				return GapPassage.tight(unit, points, boxes, wide, at, aside, 2) == INF)


## Whether the men of `unit` stand no farther before and behind its centre than its ranks are deep, give or take
## half a man's breadth: while a column is strung out its centre lags far behind its first men, and files that came
## up about it would leave the block that much short of its mark.
static func closed_up(unit: Unit) -> bool:
	var to_block := Transform2D(unit.soldier_block_world_angle(), unit.position).affine_inverse()
	var deep: float = NarrowWay.extents(unit, 0).y + unit.soldier_body_radius()
	return Array(unit._sim_soldier_pos).all(func(at: Vector2) -> bool: return absf((to_block * at).y) <= deep)


## Whether none of `boxes` holds ground that the files of `unit`, its centre `at` on a front of `on`, need
## to come up on: to where they start from if the `whole` of it is to be clear.
static func _open_at(unit: Unit, at: Vector2, boxes: Array[KeepOffBox], on: int, lost: bool, whole: bool) -> bool:
	var half: Vector2 = NarrowWay.extents(unit, unit._fronts_before[-1])
	var deep: float = NarrowWay.extents(unit, on).y
	var last: float = deep if whole else minf(deep, 2.0 * half.y - deep + unit.rank_pitch_wu())
	var ground := Rect2(_aside(unit, on, lost) - half.x, -deep, 2.0 * half.x, deep + last).grow(unit.soldier_body_radius())
	var on_field := Transform2D(unit.soldier_block_world_angle(), at)
	return not boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(on_field * PackedVector2Array([ground.position,
			Vector2(ground.end.x, ground.position.y), ground.end, Vector2(ground.position.x, ground.end.y)])))


## How far aside the centre of `unit` goes as its files come up, more of them on one flank.
static func _aside(unit: Unit, on: int, lost: bool) -> float:
	return 0.0 if lost else FilesFallBack.aside(unit._fronts_before[-1], on) * unit.file_pitch_wu()


## Where the guide of `unit` leads its centre for it to stand on `to` with its files up: short of it, so that
## he need not step back once they are beside him, or where friends or rock leave them no room there, onto it.
static func led_to(unit: Unit, to: Vector2) -> Vector2:
	var off: Vector2 = off_centre(unit)
	if off == Vector2.ZERO:
		return to
	return to + off if _open_at(unit, to + off, WaysPast.ground_about(unit), unit.formation_files(unit.soldiers),
			FilesLostPlaces.lost(unit), true) else to


## Whether one of `unit`'s men, trailing behind his place, has one of `boxes` between him and it still.
static func _behind_them(unit: Unit, boxes: Array[KeepOffBox]) -> bool:
	var places: PackedVector2Array = unit.soldier_world_slots(unit.soldiers, false)
	if boxes.is_empty() or places.size() != unit._sim_soldier_pos.size():
		return false
	return range(places.size()).any(func(i: int) -> bool:
			return boxes.any(func(b: KeepOffBox) -> bool: return b.across(unit._sim_soldier_pos[i], places[i], 0.0)))


## The friends and the rock beside `unit`, which the men who come up must not step out into; none unless it
## is coming up.
static func beside(unit: Unit) -> Array[KeepOffBox]:
	if unit._coming_up_from > 0:
		return WaysPast.ground_about(unit)
	return []


## Whether one of `boxes` lies across the way out of the man of `unit` at `at` to his `place` (both in its
## grid's own frame): the step square to his lane, or the walk up his own file from there. Were he to step
## out short of friends who stand in his file, they would hold him there while his block went on. He may
## brush by them with a shoulder.
static func shut_in(unit: Unit, boxes: Array[KeepOffBox], at: Vector2, place: Vector2) -> bool:
	var on_field := Transform2D(unit.soldier_block_world_angle(), unit.position)
	var out: Vector2 = on_field * Vector2(place.x, at.y)
	var brush: float = 0.5 * unit.soldier_body_radius()
	return boxes.any(func(b: KeepOffBox) -> bool:
		return b.across(on_field * at, out, brush) or b.across(out, on_field * place, brush))


## The men of a block whose ranks are `ranks`, those in front first.
static func by_rank(ranks: PackedInt32Array) -> Array:
	var out: Array = range(ranks.size())
	out.sort_custom(func(a: int, b: int) -> bool: return ranks[a] < ranks[b] or ranks[a] == ranks[b] and a < b)
	return out


## How far the centre of `unit`, with its files fallen back, lies from where it will once they have come up:
## short of it, as they come up beside the front rank, and aside where more fell back on one flank.
static func off_centre(unit: Unit) -> Vector2:
	if unit._fronts_before.is_empty() or unit._sim_soldier_fell_back.is_empty():
		return Vector2.ZERO
	var off: float = 0.0
	var fronts: PackedInt32Array = unit._fronts_before + PackedInt32Array([unit._file_assignment_files])
	for i in range(1, fronts.size()):
		off += FilesFallBack.aside(fronts[i - 1], fronts[i])
	var deeper: int = Array(unit.soldier_ranks(unit.soldiers)).max() + 1 - Array(FallBackLanes.ahead(unit, 0xff)).max()
	return Vector2(-off * unit.file_pitch_wu(), deeper * 0.5 * unit.rank_pitch_wu()).rotated(
			unit.soldier_block_world_angle())
