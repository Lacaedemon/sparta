class_name SoldierKeepingPlan
extends RefCounted
## Who each man of a block keeps on (SoldierKeeping), from his file and rank alone. He stands
## behind the man ahead of him in his file and beside the man next to him in his rank
## (file and rank, Asclepiodotus, Tactics 2.6), so his LEADER is the man ahead of him in his file
## and his DRESSING man the man of his rank in the nearest file toward the guide that has one; a
## file leader (2.2-2.3) with none dresses on the next file's leader toward the guide. The GUIDE,
## the right-hand file's leader (the bravest are posted on the right, 3.1-3.3), or the leader of the
## file pinned in Unit.keep_guide_file (the file the role has passed to, SoldierKeepingGuide.pass_on,
## or the guide's own file kept through a reinforcement's interleave, UnitReinforce.commit), and
## dressing on him, are this sim's own
## modelling: no source we have checked says the front dresses on a right-hand guide.

## No man: the leader of a file leader, the dressing man of a man with nobody toward the guide.
const NONE := -1


## Who each man keeps on, from the men's files and ranks (index-aligned) and the guide's file
## (-1, or a file with no men, for the right-hand file). Returns {"leaders", "dressers"}
## (PackedInt32Array, NONE where there is nobody) and "guide" (NONE for no men). Arrays that do
## not line up give empty arrays and NONE.
## With the men turned `about`, each file is led from its rear: he keeps on the man of the next rank behind him.
static func plan(files: PackedInt32Array, ranks: PackedInt32Array, guide_file: int = -1, about: bool = false) -> Dictionary:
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
		men.sort_custom(func(a: int, b: int) -> bool: return ranks[a] < ranks[b] if not about else ranks[a] > ranks[b])
		heads[f] = men[0]
		for k in range(1, men.size()):
			leaders[men[k]] = men[k - 1]
	var gi: int = order.find(guide_file)
	if gi < 0:
		gi = order.size() - 1
	for fi in range(order.size()):
		if fi == gi:
			continue
		var step: int = 1 if fi < gi else -1
		for i in by_file[order[fi]]:
			# The man of his own rank in the nearest file toward the guide that has one; a file
			# leader with none dresses on the leader of the next file toward the guide.
			for fj in range(fi + step, gi + step, step):
				var key := Vector2i(order[fj], ranks[i])
				if at.has(key):
					dressers[i] = at[key]
					break
			if dressers[i] == NONE and i == heads[order[fi]]:
				dressers[i] = heads[order[fi + step]]
	return {"leaders": leaders, "dressers": dressers, "guide": heads[order[gi]]}


## The same for the first `n` men of `unit` as they stand now, on the file its guide leads.
static func of(unit: Unit, n: int) -> Dictionary:
	var asked: Array = [unit._sim_soldier_file.slice(0, n), unit.soldier_ranks(n), unit.keep_guide_file,
			GuideFlank.about(unit)]
	if unit._keeping_plan_for != asked:   # the same men in the same places keep on the same men
		unit._keeping_plan = plan.callv(asked)
		unit._keeping_plan_for = asked
	return unit._keeping_plan.duplicate(true)


## The man `i` keeps on, whose frame and velocity he takes: his leader, or, for a file leader,
## his dressing man. NONE for the guide.
static func keeps_on(i: int, leaders: PackedInt32Array, dressers: PackedInt32Array) -> int:
	return leaders[i] if leaders[i] != NONE else dressers[i]


## Each man's rank when no deal has stored one: his depth in his file in array order, the order
## the file-major grid lays an undealt file out in (UnitFormation.file_major_block_slots).
static func ranks_in_index_order(files: PackedInt32Array) -> PackedInt32Array:
	return Remembered.answer(_ranks_known, _rank_by_index, [files]).duplicate()


static var _ranks_known: Dictionary = {}   # the last answers of _rank_by_index (Remembered)


## ranks_in_index_order, worked out.
static func _rank_by_index(files: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(files.size())
	var seen: Dictionary = {}
	for i in range(files.size()):
		var k: int = int(seen.get(files[i], 0))
		out[i] = k
		seen[files[i]] = k + 1
	return out
