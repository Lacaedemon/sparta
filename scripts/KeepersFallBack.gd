class_name KeepersFallBack
extends RefCounted
## How the men of a block that keep on each other (SoldierKeeping) fall back by files behind the middle ones
## and come up again (FilesFallBack). A man falling back drops back in the lane his file marched in till he
## sees the last man of the file he goes behind past him, and only then steps in behind; he keeps on the
## man ahead of him like any other. Coming up, the leader of each file goes across behind the others and up
## into his interval once it is open, and his men cover him (DressOnTheLine). A leader who stays in front is
## guide meanwhile. No source tells how the men went: it is the sim's own reading, as in FallBackLanes.

const NONE := SoldierKeepingPlan.NONE


## The guide of `unit`, NONE where its men do not keep on each other.
static func guide_of(unit: Unit) -> int:
	return SoldierKeepingGuide.guide_of(unit) if unit.can_keep_relationally() else NONE


## After the files of `unit`, whose guide was man `was`, have been told off to fall back, or if `up` to
## come up: the leader of the right-hand file left in front is guide, and stays it till the right-hand
## file has come up level with him (SoldierKeepingGuide.give_to_the_right).
static func hand_over(unit: Unit, was: int, up: bool) -> void:
	if was == NONE:
		return
	unit.guide_way = PackedVector2Array()   # he looks for his way afresh, from where he stands and on this front
	if up:
		unit.keep_guide_file = unit._sim_soldier_file[was]
		unit.guide_awaits_right = true
		return
	unit.guide_awaits_right = false
	unit.keep_guide_file = -1
	var to: int = SoldierKeepingGuide.guide_of(unit)
	if to != was:
		SoldierKeepingGuide.take_over(unit, was, to, -1)


## The men's `places` (SoldierKeeping.targets, from their `bodies` and `facings` and whom each `sees`), with
## each man of `unit` who falls back and is not yet behind the last man of the file he goes behind kept in his
## own lane. He drops back as far as the man he takes his distance from has still to: were each to wait till
## that one had moved, the men behind would pen in the men ahead.
static func in_lanes(unit: Unit, places: PackedVector2Array, bodies: PackedVector2Array,
		facings: PackedVector2Array, sees: Dictionary) -> PackedVector2Array:
	var n: int = places.size()
	if unit._fronts_before.is_empty() or unit._coming_up_from > 0 or unit._sim_soldier_fell_back.size() != n:
		return places
	var mark: int = 1 << (unit._fronts_before.size() - 1)   # of those who fell back last
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var last: Dictionary = {}   # the last man of each file who stayed in front
	for i in range(n):
		var f: int = unit._sim_soldier_file[i]
		if not unit._sim_soldier_fell_back[i] & mark and (not last.has(f) or ranks[i] > ranks[last[f]]):
			last[f] = i
	var out: PackedVector2Array = places.duplicate()
	var guide: int = unit._sim_soldier_file[SoldierKeepingPlan.of(unit, n)["guide"]]
	var after_whom_he_sees: Array = range(n)   # rank by rank, from the guide's file outward
	after_whom_he_sees.sort_custom(func(a: int, b: int) -> bool:
			return ranks[a] < ranks[b] or ranks[a] == ranks[b] \
					and absi(unit._sim_soldier_file[a] - guide) < absi(unit._sim_soldier_file[b] - guide))
	for i: int in after_whom_he_sees:
		var ahead: int = last.get(unit._sim_soldier_file[i], NONE)
		if ahead == NONE or not unit._sim_soldier_fell_back[i] & mark:
			continue
		var front: Vector2 = facings[ahead].normalized()
		if (bodies[ahead] - bodies[i]).dot(front) < 2.0 * unit.soldier_body_radius():
			var on: int = sees["dressers"][i] if sees["dressers"][i] != NONE else sees["leaders"][i]
			var still: float = 0.0 if on == NONE else minf(0.0, (out[on] - bodies[on]).dot(front))
			out[i] = bodies[i] + front * ((places[i] - bodies[i]).dot(front) + still)
	return out


## Where `unit` stands, read off its men (Unit.explicatio_grid_position), but for those still on their way
## to new places (Unit._couple_transit), each till he comes within a man's breadth of his. While they rally on a leader it stands by him.
static func stand(unit: Unit, n: int) -> Vector2:
	if not unit._sim_riding_back.is_empty():
		return KeepersRally.stand(unit, n)
	var local: PackedVector2Array = unit.formation_slots(n, false, false)
	if not unit.couple_transit_active(n) or local.size() != n:
		return unit.explicatio_grid_position()
	var off := Vector2.ZERO
	var formed: int = 0
	for i in range(n):
		var from_place: Vector2 = unit._sim_soldier_pos[i] - local[i].rotated(unit.soldier_block_world_angle())
		if unit._couple_transit[i] != 0 and from_place.distance_to(unit.position) > DressOnTheLine.PAST:
			continue
		unit._couple_transit[i] = 0
		off += from_place
		formed += 1
	if formed == n:
		unit.clear_couple_transit()
	return off / formed if formed > 0 else unit.explicatio_grid_position()
