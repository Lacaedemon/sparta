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
## needs, or it would fall back again at once, but where its way is open on that front all the same, its
## mark lying near them. In a ford they wait for the last man to be over.
static func has_room(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], on: int) -> bool:
	if FordPassage.in_ford(unit):
		return false
	var wide: int = unit._fronts_before[-1]
	var lost: bool = FilesLostPlaces.lost(unit)
	# Nor do men who keep on each other step out beside those still in the gap.
	var whole: bool = lost or unit.can_keep_relationally()
	var half: Vector2 = NarrowWay.extents(unit, wide)
	var deep: float = NarrowWay.extents(unit, on).y
	var body: float = unit.soldier_body_radius()
	var aside: float = 0.0 if lost else FilesFallBack.aside(wide, on) * unit.file_pitch_wu()   # more on one flank
	var last: float = deep if whole else minf(deep, 2.0 * half.y - deep + unit.rank_pitch_wu())
	var ground := Rect2(aside - half.x, -deep, 2.0 * half.x, deep + last).grow(body)
	var on_field := Transform2D(unit.soldier_block_world_angle(), unit.position)
	if boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(on_field * PackedVector2Array([ground.position,
			Vector2(ground.end.x, ground.position.y), ground.end, Vector2(ground.position.x, ground.end.y)]))):
		return false
	# The centre of the wider front: in line with the front rank, or, formed afresh, where it is.
	var from: Vector2 = on_field * Vector2(aside, 0.0 if lost else half.y - deep)
	return points.is_empty() or WaysPast.open(unit, wide, from, points) \
			or [unit.position, from].all(func(at: Vector2) -> bool:
				return GapPassage.tight(unit, points, boxes, wide, at, aside) == INF)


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
