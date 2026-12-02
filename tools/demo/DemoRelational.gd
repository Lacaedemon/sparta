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


## Each man's turn of `local` (local_turns) read the way round the grid's `front` faces: a turn
## more than a quarter turn from the front's is taken half a turn round. A man's neighbours fit
## his frame only up to that half turn: a block of men standing half a turn round in place, each
## behind his own follower and beside the wrong man, fits a half turn as well as men standing in
## their places fit none. `front` is the world direction the front rank faces in the frame the
## relations are dealt in (the dump's motion_ref slot_grid `front`: the heading, turned about with
## the grid when the men have faced about). It names no place: only which way is ahead. With no
## `front` (Vector2.ZERO, a dump from before the field), `local` is returned as it is.
static func fronted_turns(local: PackedFloat32Array, front: Vector2) -> PackedFloat32Array:
	var out: PackedFloat32Array = local.duplicate()
	if front == Vector2.ZERO:
		return out
	var anchor: float = atan2(front.x, -front.y)
	for i in range(out.size()):
		if not is_nan(out[i]) and absf(wrapf(out[i] - anchor, -PI, PI)) > PI * 0.5:
			out[i] = wrapf(out[i] + PI, -PI, PI)
	return out


## Whether man `k` is still following in a drill under way: the dump's `following`
## (DemoState.relations), 1 for each man who has not yet taken his place.
static func walking(rel: Dictionary, k: int) -> bool:
	var following: Array = rel.get("following", [])
	return k < following.size() and int(following[k]) != 0


## Whether man `k` is left out of the misslot reading: he is still walking to his place in a drill
## (walking), or the man ahead of him in his file is (his finished-grid leader, `rel`'s
## `leaders`), so the man he will stand behind is not yet there to stand behind.
static func left_out(rel: Dictionary, k: int) -> bool:
	if walking(rel, k):
		return true
	var leaders: Array = rel.get("leaders", [])
	return k < leaders.size() and int(leaders[k]) >= 0 and walking(rel, int(leaders[k]))


## How man `i` stands behind the wrong man in his column, or "" if he does not: "column", some man
## other than `leader` stands in his column nearer ahead of him than his leader does (or any man
## does, with the leader out of the column); "leader_behind", his leader stands in his column
## behind him; "front_man", he has no leader (`leader` negative: the front of his file) and some
## man stands in his column no more than `reach` ahead of him, where a leader would stand
## (DemoRelations.plan's window). Only men more than `near` ahead count as ahead of him at all: a
## man nearer stands level with him, in his own rank. The column runs along the grid's ahead axis
## turned by `turn`, `half_width` to either side of the line his leader stands on: through him,
## shifted sideways by `offset` (his leader offset, (right, behind) as the relations give it), so
## a man of a rank centred half a file under the one ahead reads his column through his leader,
## not along a line that leaves his leader and the man beside him level on its edges. A man still
## walking to his place in a drill (`rel`'s `following`) stands behind nobody yet, so he is no
## man's man ahead: he is passing, not standing in the column.
static func _column_fault(pos: Array, i: int, leader: int, turn: float,
		half_width: float, rel: Dictionary = {}, near: float = 0.0, reach: float = INF,
		offset: Vector2 = Vector2.ZERO) -> String:
	var ahead: Vector2 = Vector2.UP.rotated(turn)
	var side_axis: Vector2 = ahead.orthogonal()
	var me := Vector2(pos[i][0], pos[i][1])
	# Where his leader stands from him in the grid's frame turned by `turn`, read sideways.
	var leader_side: float = (-offset.rotated(turn)).dot(side_axis)
	var nearest_other: float = INF
	var leader_along: float = INF
	var in_window: bool = false
	for k in range(pos.size()):
		var d := Vector2(pos[k][0], pos[k][1]) - me
		var along: float = d.dot(ahead)
		if k == i or absf(d.dot(side_axis) - leader_side) > half_width or walking(rel, k):
			continue
		if k == leader and along <= 0.0:
			return "leader_behind"
		if along <= 0.0:
			continue
		if k == leader:
			leader_along = along
		elif along > near:
			nearest_other = minf(nearest_other, along)
			in_window = in_window or along <= reach
	if leader < 0:
		return "front_man" if in_window else ""
	return "column" if nearest_other < leader_along else ""


## Reading of one sample. `rms`: the larger of the per-edge RMS error (each man from the place
## behind his leader and his interval to his dressing man) and the whole block's, the RMS walk of
## every man to his fitted place (DemoRelationalFit). `far`: the farthest walk. `behind_wrong`:
## men behind another man than their leader, or in the place of their dressing man as he is in
## theirs, each read in his own turn (local_turns, the way round `front` faces: fronted_turns).
## The men `left_out` are not judged: a man still walking to his place in a drill, and a man
## whose leader is, since the relations are the finished grid's and he does not yet stand in it.
## `walking`: how many men are left out so. `judged`: how many men are judged, the men
## `behind_wrong` is a share of. `settled`: the larger of the mean distance from each man to the
## nearest fitted place of any man and from each place to the nearest man (DemoGridMatch): small
## for men on the grid whoever stands where, large for men in transit or trailing off the grid.
## A man whose own turn lies more than `turn_bound` from the front's (after the half-turn read)
## stands turned against his file's front, a part of the block standing turned round in place,
## and is wrong too. `turn_gap`: the largest such gap of any man judged. `why`: each man read
## wrong, and the first rule that read him so ("dress", "column", "leader_behind", "front_man",
## "turned").
static func read(pos: Array, rel: Dictionary, stand: float, half_width: float,
		front: Vector2 = Vector2.ZERO, turn_bound: float = INF) -> Dictionary:
	var list: Array = edges(pos, rel)
	if list.is_empty():
		return {"edges": 0, "rms": 0.0, "far": 0.0, "behind_wrong": 0, "settled": 0.0, "pieces": 0,
				"walking": 0, "judged": 0, "turn_gap": 0.0, "why": {}}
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
	var own_turn: PackedFloat32Array = fronted_turns(local_turns(placed, n), front)
	var sq: float = 0.0
	var wrong: Dictionary = {}
	for e in list:
		sq += ((e[0] as Vector2) - (e[1] as Vector2).rotated(turn)).length_squared()
	# The rank pitch is the plan's own: the distance behind his leader every leader edge names (the
	# median, so no one edge can stretch it). A man ahead of another is half a rank pitch or more
	# ahead of him (DemoRelations.plan's window); one nearer stands in his rank, level with him.
	var behinds: Array = []
	for e in list:
		if e[4] == 0:
			behinds.append(absf((e[1] as Vector2).y))
	behinds.sort()
	var rank_pitch: float = behinds[behinds.size() / 2] if not behinds.is_empty() else 0.0
	var level: float = DemoRelations.REACH_FRAC * rank_pitch
	# The relations of the finished grid are judged between men who have taken their places.
	for e in placed:
		if left_out(rel, e[2]) or left_out(rel, e[3]):
			continue
		var theta: float = own_turn[e[2]]
		if e[4] == 1:
			if ((e[0] as Vector2) + (e[1] as Vector2).rotated(theta)).length() < stand:
				if not wrong.has(e[2]):
					wrong[e[2]] = "dress"
				if not wrong.has(e[3]):
					wrong[e[3]] = "dress"
		else:
			var fault: String = _column_fault(pos, e[2], e[3], theta, half_width, rel, level, INF,
					e[1] as Vector2)
			if fault != "" and not wrong.has(e[2]):
				wrong[e[2]] = fault
	# The front man of a file has no leader: no man may stand in his column where a leader would
	# (DemoRelations.plan's window, half a rank pitch to a rank pitch and a half ahead).
	var leaders: Array = rel.get("leaders", [])
	if rank_pitch > 0.0:
		for i in range(mini(n, leaders.size())):
			if int(leaders[i]) >= 0 or left_out(rel, i) or is_nan(own_turn[i]) or wrong.has(i):
				continue
			var fault: String = _column_fault(pos, i, -1, own_turn[i], half_width, rel,
					level, (1.0 + DemoRelations.REACH_FRAC) * rank_pitch)
			if fault != "":
				wrong[i] = fault
	# A man turned against his file's front: his neighbours' frame lies more than `turn_bound`
	# from the front's, as no man standing in his file and rank lies (see turn_bound).
	var turn_gap: float = 0.0
	if front != Vector2.ZERO:
		var anchor: float = atan2(front.x, -front.y)
		for i in range(n):
			if left_out(rel, i) or is_nan(own_turn[i]):
				continue
			var gap: float = absf(wrapf(own_turn[i] - anchor, -PI, PI))
			turn_gap = maxf(turn_gap, gap)
			if gap > turn_bound and not wrong.has(i):
				wrong[i] = "turned"
	var walkers: int = 0
	for i in range(n):
		if left_out(rel, i):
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
			"pieces": grid["pieces"], "walking": walkers, "judged": n - walkers,
			"turn_gap": turn_gap, "why": wrong}
