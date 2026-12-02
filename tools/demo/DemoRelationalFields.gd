class_name DemoRelationalFields
extends RefCounted
## Expectation fields read off the men themselves: each man against the men he follows, in his
## own or his neighbour's frame, never against a slot, the unit's position or a fit of the whole
## block. A dump's `relations` (DemoState.relations) name each man's leader (ahead of him in his
## file) and dressing man (to his right in his rank) with the offsets from them as (right, behind)
## in the grid's own frame; a man's frame is that one turned onto his own facing. Pure, and a leaf.
##
## - interval_error_max: the largest gap, over every leader and dressing pair, between how far
##   apart the two men stand and how far apart their file and rank put them: a man crowded onto
##   or strayed from the man ahead of him or beside him.
## - file_offset_max: the farthest any man stands sideways of his file leader's line, the line
##   back from his leader (the man ahead of him in his file) along that man's facing.
## - rank_offset_max: the farthest any man stands ahead of or behind the line through the man
##   beside him, square to that man's facing.
## - rank_off_facing: how far the men's ranks run off square to the men's own facings, in
##   degrees: the median, over every dressing pair, of the angle between where the dressing man
##   stands and where the man's facing puts the place beside him.
## - men_out_of_order: how many men stand mirrored among their neighbours: the men ahead of and
##   behind him in his file and the men beside him in his rank stand round him with the other
##   hand than his place plans (the sign of the cross product of a file neighbour's and a rank
##   neighbour's direction from him flips). A man walked through his own block, or sent to the
##   far side of it, stands across a neighbour and counts; a turn of the block or of the men in
##   place does not. An exact count.
##
## The three distances are in world units to 0.1, the angle in degrees to 0.1.

const FIELDS: Array[String] = [
	"interval_error_max", "file_offset_max", "rank_offset_max", "rank_off_facing",
	"men_out_of_order",
]


## The field's reading of the men at `pos` facing `facings` under relations `rel`, or null when
## the field is not one of these, the arrays do not line up, or no pair is related.
static func read(field: String, pos: Array, facings: Array, rel: Dictionary):
	if not FIELDS.has(field) or pos.is_empty():
		return null
	# The facings matter only to the fields read in a man's frame. A dump taken on a casualty's
	# tick can carry facings the body layer has not reaped yet, which leaves the others readable.
	var framed: bool = field != "interval_error_max" and field != "men_out_of_order"
	if framed and facings.size() != pos.size():
		return null
	var leaders: Array = rel.get("leaders", [])
	var dress: Array = rel.get("dress", [])
	if leaders.size() != pos.size() or dress.size() != pos.size():
		return null
	if field == "interval_error_max":
		return _interval_error_max(pos, rel)
	if field == "file_offset_max":
		return _file_offset_max(pos, facings, rel)
	if field == "rank_offset_max":
		return _rank_offset_max(pos, facings, rel)
	if field == "men_out_of_order":
		return _men_out_of_order(pos, rel)
	return _rank_off_facing(pos, facings, rel)


## The turn that carries the grid's frame (front up the screen) onto a man facing `facing`.
static func _frame(facing) -> float:
	return Vector2(float(facing[0]), float(facing[1])).angle() - Vector2.UP.angle()


static func _at(pos: Array, i: int) -> Vector2:
	return Vector2(float(pos[i][0]), float(pos[i][1]))


static func _interval_error_max(pos: Array, rel: Dictionary):
	var worst: float = -1.0
	for kind in range(2):
		var who: Array = rel["leaders"] if kind == 0 else rel["dress"]
		var offs: Array = rel.get("offsets", []) if kind == 0 else rel.get("dress_offsets", [])
		for i in range(mini(who.size(), offs.size())):
			var j: int = int(who[i])
			if j < 0 or j >= pos.size():
				continue
			var planned: float = Vector2(float(offs[i][0]), float(offs[i][1])).length()
			worst = maxf(worst, absf(_at(pos, i).distance_to(_at(pos, j)) - planned))
	return null if worst < 0.0 else snappedf(worst, 0.1)


static func _file_offset_max(pos: Array, facings: Array, rel: Dictionary):
	var leaders: Array = rel["leaders"]
	var offs: Array = rel.get("offsets", [])
	if offs.size() != leaders.size():
		return null
	var worst: float = -1.0
	for i in range(pos.size()):
		var j: int = int(leaders[i])
		if j < 0 or j >= pos.size():
			continue
		var turn: float = _frame(facings[j])
		var planned: Vector2 = Vector2(float(offs[i][0]), float(offs[i][1])).rotated(turn)
		var off: Vector2 = _at(pos, i) - _at(pos, j) - planned
		worst = maxf(worst, absf(off.dot(Vector2.RIGHT.rotated(turn))))
	return null if worst < 0.0 else snappedf(worst, 0.1)


static func _rank_offset_max(pos: Array, facings: Array, rel: Dictionary):
	var dress: Array = rel["dress"]
	var offs: Array = rel.get("dress_offsets", [])
	if offs.size() != dress.size():
		return null
	var worst: float = -1.0
	for i in range(pos.size()):
		var j: int = int(dress[i])
		if j < 0 or j >= pos.size():
			continue
		var turn: float = _frame(facings[j])
		var planned: Vector2 = Vector2(float(offs[i][0]), float(offs[i][1])).rotated(turn)
		var off: Vector2 = _at(pos, j) - _at(pos, i) - planned
		worst = maxf(worst, absf(off.dot(Vector2.UP.rotated(turn))))
	return null if worst < 0.0 else snappedf(worst, 0.1)


static func _men_out_of_order(pos: Array, rel: Dictionary):
	var offs: Array = rel.get("offsets", [])
	var dress_offs: Array = rel.get("dress_offsets", [])
	var n: int = pos.size()
	if offs.size() != n or dress_offs.size() != n:
		return null
	# Each man's neighbours along his file and along his rank, as [other, planned grid vector
	# from him to the other]: his leader and the men who follow him, his dressing man and the
	# men who dress on him.
	var file_edges: Array = []
	var rank_edges: Array = []
	for i in range(n):
		file_edges.append([])
		rank_edges.append([])
	for i in range(n):
		var j: int = int(rel["leaders"][i])
		if j >= 0 and j < n:
			var o := Vector2(float(offs[i][0]), float(offs[i][1]))
			file_edges[i].append([j, -o])
			file_edges[j].append([i, o])
		var k: int = int(rel["dress"][i])
		if k >= 0 and k < n:
			var d := Vector2(float(dress_offs[i][0]), float(dress_offs[i][1]))
			rank_edges[i].append([k, d])
			rank_edges[k].append([i, -d])
	# Out of order when the men along his file and the men along his rank stand round him with
	# the other hand than his place plans: he stands mirrored among them, across a neighbour.
	# A turn of the block or of the man does not change which hand they stand on.
	var out: int = 0
	for i in range(n):
		var me: Vector2 = _at(pos, i)
		var mirrored := false
		for f in file_edges[i]:
			for r in rank_edges[i]:
				var planned: float = (f[1] as Vector2).cross(r[1])
				var actual: float = (_at(pos, f[0]) - me).cross(_at(pos, r[0]) - me)
				if planned * actual <= 0.0:
					mirrored = true
		if mirrored:
			out += 1
	return out


static func _rank_off_facing(pos: Array, facings: Array, rel: Dictionary):
	var dress: Array = rel["dress"]
	var offs: Array = rel.get("dress_offsets", [])
	if offs.size() != dress.size():
		return null
	var angles: Array = []
	for i in range(pos.size()):
		var j: int = int(dress[i])
		if j < 0 or j >= pos.size():
			continue
		var planned: Vector2 = Vector2(float(offs[i][0]), float(offs[i][1])).rotated(
				_frame(facings[i]))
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
