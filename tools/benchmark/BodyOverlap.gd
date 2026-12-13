class_name BodyOverlap
## Pure helper for tools/benchmark/BenchmarkRunner.gd: counts the soldier-body pairs whose
## discs overlap, split into foe pairs (different teams) and friend pairs (same team, different
## units or the same unit). Two bodies overlap when their centres are closer than the sum of
## their radii (Unit.soldier_body_radius), the same centre-to-centre floor the sim uses.
## Used by the benchmark's one-tick spawn check: a scenario that stages armies inside each
## other measures a recovery from an impossible state rather than a battle (see
## tools/benchmark/README.md, "Spawn staging").
##
## Input is a list of groups, one per unit: {"team": int, "radius": float, "pos": PackedVector2Array}.
## A uniform grid keyed by the largest diameter keeps the count near O(bodies) for a spread-out
## spawn.


## {bodies, foe_pairs, friend_pairs, foe_max_depth, friend_max_depth}; `bodies` is how many
## bodies were examined, so a zero pair count can be told from a check that saw nothing. Depth
## is how far the two discs interpenetrate (sum of radii minus centre distance), in world
## units, 0.0 with no pairs. A pair no deeper than `min_depth` (world units) is touching, not
## overlapping, and is left out of every count; a negative `min_depth` is treated as 0.
static func count_pairs(groups: Array, min_depth: float = 0.0) -> Dictionary:
	# A negative tolerance would count pairs whose discs are apart, beyond the grid's one-cell reach.
	min_depth = maxf(min_depth, 0.0)
	var cell: float = 1.0
	for g in groups:
		cell = maxf(cell, 2.0 * float(g["radius"]))
	var grid: Dictionary = {}   # Vector2i -> Array of [group index, body index]
	var out: Dictionary = {
		"bodies": 0, "foe_pairs": 0, "friend_pairs": 0, "foe_max_depth": 0.0, "friend_max_depth": 0.0,
	}
	for gi in range(groups.size()):
		var pos: PackedVector2Array = groups[gi]["pos"]
		out["bodies"] += pos.size()
		for bi in range(pos.size()):
			var key := Vector2i(floori(pos[bi].x / cell), floori(pos[bi].y / cell))
			if not grid.has(key):
				grid[key] = []
			grid[key].append([gi, bi])
	for key in grid:
		var here: Array = grid[key]
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var other_key := Vector2i(key.x + dx, key.y + dy)
				if not grid.has(other_key):
					continue
				var there: Array = grid[other_key]
				for a in here:
					for b in there:
						# Each unordered pair is visited from both sides across cells; keep one.
						if a[0] > b[0] or (a[0] == b[0] and a[1] >= b[1]):
							continue
						_tally(groups, a, b, min_depth, out)
	return out


static func _tally(groups: Array, a: Array, b: Array, min_depth: float, out: Dictionary) -> void:
	var ga: Dictionary = groups[a[0]]
	var gb: Dictionary = groups[b[0]]
	var pa: Vector2 = (ga["pos"] as PackedVector2Array)[a[1]]
	var pb: Vector2 = (gb["pos"] as PackedVector2Array)[b[1]]
	var reach: float = float(ga["radius"]) + float(gb["radius"])
	var floor_dist: float = reach - min_depth
	# Early out on squared distance: a pair at or beyond `floor_dist` is no deeper than min_depth.
	if floor_dist <= 0.0 or pa.distance_squared_to(pb) >= floor_dist * floor_dist:
		return
	var depth: float = reach - pa.distance_to(pb)
	if int(ga["team"]) != int(gb["team"]):
		out["foe_pairs"] += 1
		out["foe_max_depth"] = maxf(out["foe_max_depth"], depth)
	else:
		out["friend_pairs"] += 1
		out["friend_max_depth"] = maxf(out["friend_max_depth"], depth)
