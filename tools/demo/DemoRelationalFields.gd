class_name DemoRelationalFields
extends RefCounted
## Expectation fields read off the men themselves: each man against the men he follows, never
## against a slot, the unit's position or a fit of the whole block. A dump's `relations`
## (DemoState.relations) name each man's leader (ahead of him in his file) and dressing man (to
## his right in his rank) with the offsets from them as (right, behind) in the grid's own frame.
## A neighbour's frame is that grid frame turned onto where that neighbour's own other
## neighbours stand, so a turn or fold of the block, or of the men in place, reads as nothing.
## Pure, and a leaf.
##
## - interval_error_max: the largest gap, over every leader and dressing pair, between how far
##   apart the two men stand and how far apart their file and rank put them: a man crowded onto
##   or strayed from the man ahead of him or beside him.
## - file_offset_max: the farthest any man stands sideways of his place on his file leader's
##   line: the line back from his leader (the man ahead of him in his file) along the file as it
##   runs through his leader (to the man ahead of his leader, or square to his leader's rank in
##   the front rank), measured from where his planned offset puts him on it.
## - rank_offset_max: the farthest any man stands ahead of or behind his place on the line through
##   the man beside him (his dressing man), along that man's own rank, measured from where the
##   planned dressing offset puts him.
## - rank_off_facing: how far the men's ranks run off square to the men's own facings, in
##   degrees: the median, over every dressing pair, of the angle between where the dressing man
##   stands and where the man's facing puts the place beside him. A turn the men made in place
##   without moving reads its size.
## - men_out_of_order: how many men stand mirrored among their neighbours: the men ahead of and
##   behind him in his file and the men beside him in his rank stand round him with the other
##   hand than his place plans (the sign of the cross product of a file neighbour's and a rank
##   neighbour's direction from him flips, or is zero because he stands on the line through
##   them). A man walked through his own block stands across a neighbour and counts; a turn of
##   the block or of the men in place does not. An exact count, null when no man has both a file
##   and a rank neighbour planned off one line from him.
##
## The three distances are in world units to 0.1, the angle in degrees to 0.1.

const FIELDS: Array[String] = [
	"interval_error_max", "file_offset_max", "rank_offset_max", "rank_off_facing",
	"men_out_of_order",
]


## The field's reading of the men at `pos` facing `facings` under relations `rel`, or null when
## the field is not one of these, the arrays do not line up, or no pair is related. Only
## rank_off_facing reads the facings: a dump taken on a casualty's tick can carry facings the
## body layer has not reaped yet, which leaves the other fields readable.
static func read(field: String, pos: Array, facings: Array, rel: Dictionary):
	if not FIELDS.has(field) or pos.is_empty():
		return null
	var n: int = pos.size()
	for key in ["leaders", "dress", "offsets", "dress_offsets"]:
		var list = rel.get(key)
		if not (list is Array) or list.size() != n:
			return null
	if field == "rank_off_facing":
		return _rank_off_facing(pos, facings, rel) if facings.size() == n else null
	if field == "interval_error_max":
		return _interval_error_max(pos, rel)
	var edges: Dictionary = _edges(rel, n)
	if field == "men_out_of_order":
		return _men_out_of_order(pos, edges)
	return _line_offset_max(pos, rel, edges, field == "file_offset_max")


static func _at(pos: Array, i: int) -> Vector2:
	return Vector2(float(pos[i][0]), float(pos[i][1]))


static func _vec(pair) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))


## Each man's neighbours along his file and along his rank, as [other, planned grid vector from
## him to the other, whether he follows the other]: his leader and the men who follow him, his
## dressing man and the men who dress on him. The man he follows comes first in each list,
## whatever the roster order.
static func _edges(rel: Dictionary, n: int) -> Dictionary:
	var file_edges: Array = []
	var rank_edges: Array = []
	for i in range(n):
		file_edges.append([])
		rank_edges.append([])
	for i in range(n):
		var j: int = int(rel["leaders"][i])
		if j >= 0 and j < n:
			var o: Vector2 = _vec(rel["offsets"][i])
			file_edges[i].push_front([j, -o, true])
			file_edges[j].append([i, o, false])
		var k: int = int(rel["dress"][i])
		if k >= 0 and k < n:
			var d: Vector2 = _vec(rel["dress_offsets"][i])
			rank_edges[i].push_front([k, d, true])
			rank_edges[k].append([i, -d, false])
	return {"file": file_edges, "rank": rank_edges}


## The turn carrying the grid frame onto man `j` as his neighbours other than `other` stand.
## Along his file (`along_file`) it is read off the man he follows in it, else off his rank (the
## man he dresses on, then the men dressing on him), and only then off another man following
## him; along his rank, the same with file and rank swapped. A line is read along itself, so a
## file's line is not tipped by a rank whose men stand at a different depth, and a second man
## following the same leader (or dressing on the same man) never sets the line the first is
## judged against while any other neighbour can. Null when he has no other neighbour.
static func _turn_at(pos: Array, edges: Dictionary, j: int, other: int, along_file: bool):
	var line: Array = edges["file" if along_file else "rank"][j]
	var across: Array = edges["rank" if along_file else "file"][j]
	var order: Array = line.filter(func(e): return e[2]) + across \
			+ line.filter(func(e): return not e[2])
	for e in order:
		if int(e[0]) == other:
			continue
		var actual: Vector2 = _at(pos, e[0]) - _at(pos, j)
		if actual == Vector2.ZERO or (e[1] as Vector2) == Vector2.ZERO:
			continue
		return (e[1] as Vector2).angle_to(actual)
	return null


static func _interval_error_max(pos: Array, rel: Dictionary):
	var worst: float = -1.0
	for kind in range(2):
		var who: Array = rel["leaders"] if kind == 0 else rel["dress"]
		var offs: Array = rel["offsets"] if kind == 0 else rel["dress_offsets"]
		for i in range(pos.size()):
			var j: int = int(who[i])
			if j < 0 or j >= pos.size():
				continue
			var planned: float = _vec(offs[i]).length()
			worst = maxf(worst, absf(_at(pos, i).distance_to(_at(pos, j)) - planned))
	return null if worst < 0.0 else snappedf(worst, 0.1)


## file_offset_max (`files`) or rank_offset_max: each man against the line through his leader
## (sideways of it) or through his dressing man (ahead of or behind it), in that neighbour's
## frame.
static func _line_offset_max(pos: Array, rel: Dictionary, edges: Dictionary, files: bool):
	var who: Array = rel["leaders"] if files else rel["dress"]
	var offs: Array = rel["offsets"] if files else rel["dress_offsets"]
	var worst: float = -1.0
	for i in range(pos.size()):
		var j: int = int(who[i])
		if j < 0 or j >= pos.size():
			continue
		var turn = _turn_at(pos, edges, j, i, files)
		if turn == null:
			continue
		var planned: Vector2 = _vec(offs[i]).rotated(turn)
		# A leader edge places the man at his leader plus the offset; a dressing edge places the
		# dressing man at the man plus the offset.
		var off: Vector2 = (_at(pos, i) - _at(pos, j) - planned) if files \
				else (_at(pos, j) - _at(pos, i) - planned)
		var across: Vector2 = Vector2.RIGHT.rotated(turn) if files else Vector2.UP.rotated(turn)
		worst = maxf(worst, absf(off.dot(across)))
	return null if worst < 0.0 else snappedf(worst, 0.1)


## Out of order when the men along his file and the men along his rank stand round him with the
## other hand than his place plans: he stands mirrored among them, across a neighbour. A turn of
## the block or of the man does not change which hand they stand on.
static func _men_out_of_order(pos: Array, edges: Dictionary):
	var out: int = 0
	var judged := false
	for i in range(pos.size()):
		var me: Vector2 = _at(pos, i)
		var mirrored := false
		for f in edges["file"][i]:
			for r in edges["rank"][i]:
				var planned: float = (f[1] as Vector2).cross(r[1])
				# A file and a rank neighbour planned on one line give no hand to keep.
				if planned == 0.0:
					continue
				judged = true
				var actual: float = (_at(pos, f[0]) - me).cross(_at(pos, r[0]) - me)
				if planned * actual <= 0.0:
					mirrored = true
		if mirrored:
			out += 1
	return out if judged else null


## The turn that carries the grid's frame (front up the screen) onto a man facing `facing`.
static func _frame(facing) -> float:
	return _vec(facing).angle() - Vector2.UP.angle()


static func _rank_off_facing(pos: Array, facings: Array, rel: Dictionary):
	var angles: Array = []
	for i in range(pos.size()):
		var j: int = int(rel["dress"][i])
		# A man with no facing (a zeroed entry) has no square to be off.
		if j < 0 or j >= pos.size() or _vec(facings[i]) == Vector2.ZERO:
			continue
		var planned: Vector2 = _vec(rel["dress_offsets"][i]).rotated(_frame(facings[i]))
		var actual: Vector2 = _at(pos, j) - _at(pos, i)
		if planned == Vector2.ZERO or actual == Vector2.ZERO:
			continue
		angles.append(absf(rad_to_deg(planned.angle_to(actual))))
	if angles.is_empty():
		return null
	angles.sort()
	var mid: int = angles.size() / 2
	var median: float = angles[mid] if angles.size() % 2 == 1 \
			else (angles[mid - 1] + angles[mid]) * 0.5
	return snappedf(median, 0.1)
