class_name SoldierKeepingPlan
extends RefCounted
## Who each man of a block keeps on (SoldierKeeping), from his file and rank alone. He stands
## behind the man ahead of him in his file and beside the man next to him in his rank
## (Asclepiodotus, Tactics 2.6), so his LEADER is the man ahead of him in his file and his
## DRESSING man the man of his rank in the nearest file to his right that has one; a file leader
## (2.2-2.3) with no such man dresses on the leader of the next file. The one file leader with
## nobody to his
## right is the GUIDE, the right-hand file leader the front dresses on (3.1-3.5).

## No man: the leader of a file leader, the dressing man of a man with nobody to his right.
const NONE := -1


## Who each man keeps on, from the men's files and ranks (index-aligned). Returns
## {"leaders", "dressers"} (PackedInt32Array, NONE where there is nobody) and "guide" (NONE for no
## men). Arrays that do not line up give empty arrays and NONE.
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
	for fi in range(order.size()):
		for i in by_file[order[fi]]:
			# The man of his own rank in the nearest file to his right that has one; a file leader
			# with none dresses on the leader of the next file to his right.
			for fj in range(fi + 1, order.size()):
				var key := Vector2i(order[fj], ranks[i])
				if at.has(key):
					dressers[i] = at[key]
					break
			if dressers[i] == NONE and i == heads[order[fi]] and fi + 1 < order.size():
				dressers[i] = heads[order[fi + 1]]
	return {"leaders": leaders, "dressers": dressers, "guide": heads[order[order.size() - 1]]}


## The man `i` keeps on, whose frame and velocity he takes: his leader, or, for a file leader,
## his dressing man. NONE for the guide.
static func keeps_on(i: int, leaders: PackedInt32Array, dressers: PackedInt32Array) -> int:
	return leaders[i] if leaders[i] != NONE else dressers[i]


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


## The guide's mark this tick, and how many points of his path he has passed: the first point of
## `path` (points he walks in turn) unless he stands within `reach` of it and another follows, in
## which case he heads for the next. Returns {"mark", "passed"}; with no path, where he stands.
static func guide_step(pos: Vector2, path: PackedVector2Array, reach: float) -> Dictionary:
	if path.is_empty():
		return {"mark": pos, "passed": 0}
	var passed: int = 0
	while passed + 1 < path.size() and pos.distance_to(path[passed]) <= reach:
		passed += 1
	return {"mark": path[passed], "passed": passed}
