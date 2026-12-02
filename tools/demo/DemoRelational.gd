class_name DemoRelational
extends RefCounted
## The men judged against the men they follow, never against a point of the world. A dump's
## `relations` (DemoState.relations) name each man's leader (ahead in his file) and dressing man
## (to his right in his rank) with the offsets from them in the grid's own frame as (right,
## behind), so a turn, shift or fold of the grid cannot read as an error. Pure, and a leaf.


## Each relation edge at `pos`: [actual world vector, grid-frame target, man, other, kind], kind
## 0 for a leader edge (man behind other) and 1 for a dressing edge (other to the man's right).
static func edges(pos: Array, rel: Dictionary) -> Array:
	var out: Array = []
	if not rel.has("leaders"):
		return out
	for kind in range(2):
		var who: Array = rel["leaders"] if kind == 0 else rel["dress"]
		var offs: Array = rel["offsets"] if kind == 0 else rel["dress_offsets"]
		for i in range(mini(who.size(), pos.size())):
			var j: int = int(who[i])
			if j < 0 or j >= pos.size():
				continue
			var a := Vector2(pos[i][0], pos[i][1])
			var b := Vector2(pos[j][0], pos[j][1])
			out.append([(a - b) if kind == 0 else (b - a),
					Vector2(offs[i][0], offs[i][1]), i, j, kind])
	return out


## The rotation that best fits every edge's target onto the men (2-D Kabsch over edge vectors).
static func angle(edge_list: Array) -> float:
	var dot_sum: float = 0.0
	var cross_sum: float = 0.0
	for e in edge_list:
		dot_sum += (e[1] as Vector2).dot(e[0])
		cross_sum += (e[1] as Vector2).cross(e[0])
	return atan2(cross_sum, dot_sum)


## Each man's own turn of the grid's frame: the rotation that best fits the relation edges he can
## see (2-D Kabsch over edge vectors) -- his own, and those of the men he follows or dresses on and
## of the men who follow or dress on him. It is read from his neighbours alone, never from the
## block as a whole: a grid that looks the same half a turn round (a rank centred under the one
## ahead, say) cannot turn it, since a man's leader still stands ahead of him in his file. The
## window is small, so a man's own edges weigh in it: in a piece of two or three men, a man
## standing off his place can turn his own frame toward where he stands. NAN for a man no edge
## reaches. `n` is the number of men.
static func local_turns(edge_list: Array, n: int) -> PackedFloat32Array:
	var touching: Array = []
	var near: Array = []
	for i in range(n):
		touching.append([])
		near.append([i])
	for k in range(edge_list.size()):
		var a: int = edge_list[k][2]
		var b: int = edge_list[k][3]
		touching[a].append(k)
		touching[b].append(k)
		near[a].append(b)
		near[b].append(a)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var seen: Dictionary = {}
		var dot_sum: float = 0.0
		var cross_sum: float = 0.0
		for m in near[i]:
			for k in touching[m]:
				if seen.has(k):
					continue
				seen[k] = true
				dot_sum += (edge_list[k][1] as Vector2).dot(edge_list[k][0])
				cross_sum += (edge_list[k][1] as Vector2).cross(edge_list[k][0])
		out[i] = NAN if seen.is_empty() else atan2(cross_sum, dot_sum)
	return out


## Whether man `k` is still walking to the place a drill under way gives him: the dump's
## `following` (DemoState.relations), 1 for each man who has not yet taken his place.
static func walking(rel: Dictionary, k: int) -> bool:
	var following: Array = rel.get("following", [])
	return k < following.size() and int(following[k]) != 0


## Whether some man other than `leader` stands in man `i`'s column nearer ahead of him than his
## leader does (or any man does, with the leader out of the column): he is behind the wrong man.
## The column runs along the grid's ahead axis turned by `turn`, `half_width` to either side. A man
## still walking to his place in a drill (`rel`'s `following`) stands behind nobody yet, so he is
## no man's man ahead: he is passing, not standing in the column.
static func _behind_wrong_man(pos: Array, i: int, leader: int, turn: float,
		half_width: float, rel: Dictionary = {}) -> bool:
	var ahead: Vector2 = Vector2.UP.rotated(turn)
	var me := Vector2(pos[i][0], pos[i][1])
	var nearest_other: float = INF
	var leader_along: float = INF
	for k in range(pos.size()):
		var d := Vector2(pos[k][0], pos[k][1]) - me
		var along: float = d.dot(ahead)
		if k == i or along <= 0.0 or absf(d.dot(ahead.orthogonal())) > half_width \
				or walking(rel, k):
			continue
		if k == leader:
			leader_along = along
		else:
			nearest_other = minf(nearest_other, along)
	return nearest_other < leader_along


## Reading of one sample. `rms`: the larger of the per-edge RMS error (each man from the place
## behind his leader and his interval to his dressing man) and the whole block's, the RMS walk of
## every man to his fitted place (DemoRelationalFit). `far`: the farthest walk. `behind_wrong`:
## men behind another man than their leader, or in the place of their dressing man as he is in
## theirs, each read in his own turn (local_turns); men still walking to their places in a drill
## are neither judged nor counted. `walking`: how many men are still walking to their places in a
## drill (the dump's `following`), and so left out. `settled`: the larger of the mean distance
## from each man to the nearest fitted place of any man and from each place to the nearest man
## (DemoGridMatch): small for men on the grid whoever stands where, large for men in transit or
## trailing off the grid.
static func read(pos: Array, rel: Dictionary, stand: float, half_width: float) -> Dictionary:
	var list: Array = edges(pos, rel)
	if list.is_empty():
		return {"edges": 0, "rms": 0.0, "far": 0.0, "behind_wrong": 0, "settled": 0.0, "pieces": 0,
				"walking": 0}
	var n: int = pos.size()
	var grid: Dictionary = DemoRelationalFit.grid(rel, n)
	var fit: Dictionary = DemoRelationalFit.fit(pos, grid["places"], grid["piece"], stand)
	var cells: PackedVector2Array = fit["cells"]
	var turn: float = angle(list)
	# A man's turn is read only from relations between men who have taken their places: a man
	# still walking to his does not yet stand in the finished grid, so his edges would pull the
	# turn of the men beside him round.
	var placed: Array = []
	for e in list:
		if not walking(rel, e[2]) and not walking(rel, e[3]):
			placed.append(e)
	var own_turn: PackedFloat32Array = local_turns(placed, n)
	var sq: float = 0.0
	var wrong: Dictionary = {}
	for e in list:
		sq += ((e[0] as Vector2) - (e[1] as Vector2).rotated(turn)).length_squared()
	# A man still walking to his place in a drill is judged once he has taken it: until then
	# the relations of the finished grid are not yet his, and he is left out (`walking`).
	for e in placed:
		var theta: float = own_turn[e[2]]
		if e[4] == 1:
			if ((e[0] as Vector2) + (e[1] as Vector2).rotated(theta)).length() < stand:
				wrong[e[2]] = true
				wrong[e[3]] = true
		elif _behind_wrong_man(pos, e[2], e[3], theta, half_width, rel):
			wrong[e[2]] = true
	var walkers: int = 0
	for i in range(n):
		if walking(rel, i):
			walkers += 1
	var walk_sq: float = 0.0
	var far: float = 0.0
	var near_sum: float = 0.0
	var fill_sum: float = 0.0
	for i in range(n):
		var walk: float = Vector2(pos[i][0], pos[i][1]).distance_to(cells[i])
		walk_sq += walk * walk
		far = maxf(far, walk)
		near_sum += fit["near"][i]
		fill_sum += fit["fill"][i]
	return {"edges": list.size(), "rms": maxf(sqrt(sq / list.size()), sqrt(walk_sq / n)),
			"far": far, "behind_wrong": wrong.size(), "settled": maxf(near_sum, fill_sum) / n,
			"pieces": grid["pieces"], "walking": walkers}
