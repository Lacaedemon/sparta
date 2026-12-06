class_name SoldierKeeping
extends RefCounted
## Relational formation keeping: each man of a block keeps his station on men he can see, not on
## a slot laid out from the unit's position.
##
## The drill manuals give a man two relations. He stands behind the man ahead of him in his file
## and beside the man next to him in his rank (Asclepiodotus, Tactics 2.6: those one behind
## another keep file, those side by side keep rank). The file leader leads his file (2.2-2.3),
## and the line of file leaders binds the phalanx together (3.5). So each man here has a LEADER,
## the man ahead of him in his file, and a DRESSING man, the man of his rank in the next file to
## his right; a file leader dresses on the leader of the next file to his right. The one file
## leader with nobody to his right is the GUIDE, the right-hand file leader the whole front
## dresses on, link by link. The guide walks his own path (guide_step), and every other man
## follows from what he sees.
##
## A man's place is set in the frame of the man he keeps on (his leader, or a file leader's
## dressing man): across that man's front he covers his leader, or stands his intervals to the
## left of his dressing man; along it he stands level with his dressing man, or, with nobody to
## his right, a rank pitch behind his leader for each rank between them. The intervals are the
## ones the order sets (Asclepiodotus 4). Every input is read as the men stood when the tick
## began, so no man reads another's step of the same tick.

## No man: the leader of a file leader, the dressing man of a man with nobody to his right.
const NONE := -1


## Who each man keeps on, from the men's files and ranks (index-aligned). Returns
## {"leaders", "dressers"} (PackedInt32Array, NONE where there is nobody) and "guide" (the index
## of the file leader with nobody to his right, NONE for no men). Arrays that do not line up give
## empty arrays and NONE.
static func plan(files: PackedInt32Array, ranks: PackedInt32Array) -> Dictionary:
	var n: int = files.size()
	var leaders := PackedInt32Array()
	var dressers := PackedInt32Array()
	if ranks.size() != n or n == 0:
		return {"leaders": leaders, "dressers": dressers, "guide": NONE}
	leaders.resize(n)
	leaders.fill(NONE)
	dressers.resize(n)
	dressers.fill(NONE)
	# The men of each file, and of each (file, rank).
	var at: Dictionary = {}
	var by_file: Dictionary = {}
	for i in range(n):
		at[Vector2i(files[i], ranks[i])] = i
		if not by_file.has(files[i]):
			by_file[files[i]] = []
		by_file[files[i]].append(i)
	var order: Array = by_file.keys()
	order.sort()
	var heads: Dictionary = {}
	for f in order:
		var men: Array = by_file[f]
		men.sort_custom(func(a: int, b: int) -> bool: return ranks[a] < ranks[b])
		heads[f] = men[0]
		for k in range(1, men.size()):
			leaders[men[k]] = men[k - 1]
	var guide: int = NONE
	for fi in range(order.size()):
		var f: int = order[fi]
		var head: int = heads[f]
		if fi + 1 < order.size():
			dressers[head] = heads[order[fi + 1]]
		else:
			guide = head
		for i in by_file[f]:
			if i == head:
				continue
			# The man of his own rank in the nearest file to his right that has one.
			for fj in range(fi + 1, order.size()):
				var key := Vector2i(order[fj], ranks[i])
				if at.has(key):
					dressers[i] = at[key]
					break
	return {"leaders": leaders, "dressers": dressers, "guide": guide}


## The man `i` keeps on, whose frame and velocity he takes: his leader, or, for a file leader,
## his dressing man. NONE for the guide.
static func keeps_on(i: int, leaders: PackedInt32Array, dressers: PackedInt32Array) -> int:
	return leaders[i] if leaders[i] != NONE else dressers[i]


## Each man's place under `keeping` (plan's result), index-aligned with `bodies`: `bodies`,
## `facings`, `files` and `ranks` are the men as they stood when the tick began; `file_pitch` and
## `rank_pitch` the intervals between files and ranks. The guide's entry is where he stands; he
## steers by guide_step. Arrays that do not line up give an empty result.
static func places(bodies: PackedVector2Array, facings: PackedVector2Array,
		files: PackedInt32Array, ranks: PackedInt32Array, keeping: Dictionary,
		file_pitch: float, rank_pitch: float) -> PackedVector2Array:
	var n: int = bodies.size()
	var leaders: PackedInt32Array = keeping.get("leaders", PackedInt32Array())
	var dressers: PackedInt32Array = keeping.get("dressers", PackedInt32Array())
	var out := PackedVector2Array()
	if facings.size() < n or files.size() != n or ranks.size() != n or leaders.size() != n \
			or dressers.size() != n:
		return out
	out.resize(n)
	for i in range(n):
		var ref: int = keeps_on(i, leaders, dressers)
		if ref == NONE:
			out[i] = bodies[i]
			continue
		var front: Vector2 = facings[ref].normalized()
		var right: Vector2 = SoldierFollow.right_of(front)
		var lead: int = leaders[i]
		var dress: int = dressers[i]
		# Across the front: cover the man ahead, or stand the intervals left of the man to the right.
		var across: Vector2 = bodies[lead] if lead != NONE \
				else bodies[dress] - right * float(files[dress] - files[i]) * file_pitch
		# Along it: level with the man to the right, or a rank pitch a rank behind the man ahead.
		var depth: Vector2 = bodies[dress] - front * float(ranks[i] - ranks[dress]) * rank_pitch \
				if dress != NONE \
				else bodies[lead] - front * float(ranks[i] - ranks[lead]) * rank_pitch
		out[i] = right * across.dot(right) + front * depth.dot(front)
	return out


## This tick's keeping for `unit`'s first `n` men (Unit.keeps_relationally), read from where
## they stood and how they moved when the tick began: plan's "leaders", "dressers" and "guide";
## "followers", the man behind each in his file (NONE for the last); "bodies" and "vels", the
## men's positions and velocities at the start of the tick; and "places", each man's place, the
## guide's being his mark on guide_path. Drops from guide_path the points the guide has passed.
## Nothing here reads unit.position or the slot grid.
static func targets(unit: Unit, n: int) -> Dictionary:
	var files: PackedInt32Array = unit._sim_soldier_file.slice(0, n)
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var keeping: Dictionary = plan(files, ranks)
	var bodies: PackedVector2Array = unit._sim_soldier_pos.slice(0, n)
	var vels: PackedVector2Array = unit._sim_body_vel.slice(0, n)
	var leaders: PackedInt32Array = keeping["leaders"]
	var followers := PackedInt32Array()
	followers.resize(n)
	followers.fill(NONE)
	for i in range(leaders.size()):
		if leaders[i] != NONE:
			followers[leaders[i]] = i
	var out: PackedVector2Array = places(bodies, unit._sim_soldier_facing, files, ranks, keeping,
			unit.file_pitch_wu(), unit.rank_pitch_wu())
	var guide: int = keeping["guide"]
	if guide != NONE and out.size() == n:
		var step: Dictionary = guide_step(bodies[guide], unit.guide_path,
				2.0 * unit.soldier_body_radius())
		var passed: int = step["passed"]
		if passed > 0:
			unit.guide_path = unit.guide_path.slice(passed)
		out[guide] = step["mark"]
	keeping["followers"] = followers
	keeping["bodies"] = bodies
	keeping["vels"] = vels
	keeping["places"] = out
	return keeping


## Each man's rank when no deal has stored one: his depth in his file in array order, the order
## the file-major grid lays an undealt file out in (UnitFormation.file_major_block_slots).
static func ranks_in_index_order(files: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(files.size())
	var seen: Dictionary = {}
	for i in range(files.size()):
		var k: int = int(seen.get(files[i], 0))
		out[i] = k
		seen[files[i]] = k + 1
	return out


## The guide's mark this tick, and whether he has passed a point of his path: the first point of
## `path` (a list of points he walks in turn) unless he stands within `reach` of it and another
## follows, in which case he has reached it and heads for the next. Returns {"mark", "passed"}.
## With no path his mark is where he stands.
static func guide_step(pos: Vector2, path: PackedVector2Array, reach: float) -> Dictionary:
	if path.is_empty():
		return {"mark": pos, "passed": 0}
	var passed: int = 0
	while passed + 1 < path.size() and pos.distance_to(path[passed]) <= reach:
		passed += 1
	return {"mark": path[passed], "passed": passed}
