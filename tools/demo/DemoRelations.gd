class_name DemoRelations
extends RefCounted
## Who each man stands behind and beside, read off the block's grid: the relations a dump
## carries so an offline analyzer can judge the men against the men they follow, never
## against a point of the grid in the world. A man's place is his identity (his file and rank),
## so the plan names the man ahead of him in his file (`leaders`) and the man next to him in
## his rank (`dress`), each with the offset that places him there in his own frame as
## (to his own right, behind him) -- the shape SoldierFollow.place reads.
##
## Pure: plain values in, plain values out. The grid is the unit's own, laid out in its local
## frame (local x to the right, local y behind, before the lateral mirror is applied), so the
## plan is the same wherever the block stands or however its grid is folded.

## A man with no one ahead of him in his file, or no one beside him.
const NONE := -1
## A man's neighbour must lie within this fraction of a pitch of his own line or column.
const REACH_FRAC := 0.5


## The plan for the men at `local` (index-aligned): `leaders` and `dress` (index or NONE) and
## the matching `offsets` and `dress_offsets`, as (right, behind) in the man's own frame.
## `mirror` is -1.0 when the grid's local x runs to the man's left (a mirrored reform), else 1.0.
static func plan(local: PackedVector2Array, mirror: float, file_pitch: float,
		rank_pitch: float) -> Dictionary:
	var n: int = local.size()
	var leaders := PackedInt32Array()
	var dress := PackedInt32Array()
	var offsets := PackedVector2Array()
	var dress_offsets := PackedVector2Array()
	leaders.resize(n)
	dress.resize(n)
	offsets.resize(n)
	dress_offsets.resize(n)
	for i in range(n):
		leaders[i] = NONE
		dress[i] = NONE
		var best_ahead: float = INF
		var best_beside: float = INF
		for j in range(n):
			if j == i:
				continue
			var d: Vector2 = local[i] - local[j]
			var ahead: float = d.y
			if ahead > REACH_FRAC * rank_pitch and ahead < (1.0 + REACH_FRAC) * rank_pitch \
					and absf(d.x) <= REACH_FRAC * file_pitch + 0.01 and absf(d.x) < best_ahead:
				best_ahead = absf(d.x)
				leaders[i] = j
				offsets[i] = Vector2(d.x * mirror, d.y)
			var beside: float = -d.x
			if absf(d.y) <= REACH_FRAC * rank_pitch and beside > REACH_FRAC * file_pitch \
					and beside < (1.0 + REACH_FRAC) * file_pitch and beside < best_beside:
				best_beside = beside
				dress[i] = j
				dress_offsets[i] = Vector2(-d.x * mirror, -d.y)
	return {"leaders": leaders, "offsets": offsets, "dress": dress, "dress_offsets": dress_offsets}


## The offsets of `plan` for a block that opens its files to let a relief through
## (Unit._apply_relief_corridor_to_slots): each man still follows and dresses on the same men,
## at the distance the opened grid `opened` puts between them. `mirror` as in plan().
## `closed` is the grid `plan_of` was read off: the result's `aside` is the farthest any man's
## place in the opened grid lies from his place in that one.
static func opened_offsets(plan_of: Dictionary, closed: PackedVector2Array,
		opened: PackedVector2Array, mirror: float) -> Dictionary:
	var offsets: PackedVector2Array = plan_of["offsets"].duplicate()
	var dress_offsets: PackedVector2Array = plan_of["dress_offsets"].duplicate()
	var aside: float = 0.0
	for i in range(opened.size()):
		aside = maxf(aside, opened[i].distance_to(closed[i]))
		var leader: int = plan_of["leaders"][i]
		if leader != NONE:
			var behind: Vector2 = opened[i] - opened[leader]
			offsets[i] = Vector2(behind.x * mirror, behind.y)
		var dressed_on: int = plan_of["dress"][i]
		if dressed_on != NONE:
			var beside: Vector2 = opened[dressed_on] - opened[i]
			dress_offsets[i] = Vector2(beside.x * mirror, beside.y)
	return {"offsets": offsets, "dress_offsets": dress_offsets, "aside": aside}


## Each man's file: the root of his chain of leaders, so men sharing a root stand in one file.
## `leaders` is a plan's (or a dump's) index array.
static func files(leaders: Array) -> Array:
	var out: Array = []
	for i in range(leaders.size()):
		var root: int = i
		var hops: int = 0
		while int(leaders[root]) >= 0 and hops <= leaders.size():
			root = int(leaders[root])
			hops += 1
		out.append(root)
	return out
