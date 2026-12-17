class_name PushBackGiveWay
extends RefCounted
## SoldierPushBack's rule of the road between two comrades in each other's way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The rule of the road between two comrades of `c` who both stop short of others (neither is
## shoved along by a fight or a flight). A man under his own steering never walks into a comrade,
## so any passing happens before they touch. A pair is in each other's way when either was stopped
## short of the other (`cut`) and neither has a free way to slide along him (a man stopped short of
## a third comrade as well has none), or when they are coming down each other's lane (_in_lane),
## among the pairs and each man with the comrade he found in his way (`ahead`, _ahead).
## Then the man who must go round is a walker: of a man heading for the other (his own step `want`
## has some part toward him) and one not, the one heading for him steps aside, and a man standing
## at his place (no step of his own) is never in anyone's way, so holds. When both head for each other, the one farther from his own place steps
## aside, and if he has no room on either side, the other does. When neither heads for the other,
## both hold. Stepping aside (_sidestep) is read afresh each tick, so he keeps stepping aside
## until he is out of the other's lane; _keep_beside then stops him closing back in until they
## are past, and he goes on. One exception to going round: a walker stopped short of a man of his
## own file who stands between him and his place waits on him (_keeps_behind), and that man does
## not step aside for him either, so the file keeps its order.
static func _give_way(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, delta: float, grid: Grid, look: float,
		ahead: PackedInt32Array) -> void:
	var n: int = c.pos.size()
	var stopped := PackedInt32Array()   # how many comrades each man stopped short of
	stopped.resize(n)
	for k in range(0, pairs.size(), 2):
		stopped[pairs[k]] += cut[k]
		stopped[pairs[k + 1]] += cut[k + 1]
	var meets := pairs.duplicate()   # the pairs, then each man and the comrade in his way
	for m in range(n):
		if ahead[m] >= 0:
			meets.append(m)
			meets.append(ahead[m])
	var stepped := PackedByteArray()   # a man sidesteps once a tick, for the first man he meets
	stepped.resize(n)
	for k in range(0, meets.size(), 2):
		var i: int = meets[k]
		var j: int = meets[k + 1]
		if stepped[i] == 1 or stepped[j] == 1 or c.team[i] != c.team[j] \
				or c.down[i] == 1 or c.down[j] == 1 or c.stops[i] == 0 or c.stops[j] == 0:
			continue
		# Either man stopped short of the other, and no man who stopped has a free way to slide.
		var blocked: bool = k < pairs.size() and (cut[k] == 1 or cut[k + 1] == 1) \
				and not (cut[k] == 1 and stopped[i] == 1 and _gets_on(c, i, want)) \
				and not (cut[k + 1] == 1 and stopped[j] == 1 and _gets_on(c, j, want))
		if not blocked and not PushBackLanes._in_lane(c, i, j, want):
			continue
		var y: int = _yields(c, i, j, want)
		if y < 0:
			continue
		var o: int = j if y == i else i
		if PushBackLanes._keeps_behind(c, y, o):
			continue
		if not _on_place_of(c, o, y) and PushBackSidestep._sidestep(c, grid, look, y, o, want, delta):
			stepped[y] = 1
		elif _heads(c, o, y, want) and not _on_place_of(c, y, o) \
				and PushBackSidestep._sidestep(c, grid, look, o, y, want, delta):
			stepped[o] = 1


## Whether man `o` of `c`, of another unit than comrade `y`, stands on y's place: the place y is
## going to lies nearer to where o stood when the tick began than the two touch. Going round o then
## brings y no nearer his place, which o's body fills, so y does not step aside for him: he holds
## where he stopped short, as any man does who is stopped short of a comrade and has no way on
## (stepping aside, he would read the side afresh off his place each tick and step back again the
## next). Only a man of another unit can stand on y's place and stay: the order of y's own unit
## deals its men's places no nearer than they touch (PushBackUnits.same_unit_touch), so a man of
## his own unit over y's place stands off his own and goes on to it, while two blocks' places can
## lie over each other, as when a block turning in place swings its men across a neighbour's. A man
## with no place given (Crowd.place zero) goes by his own step and is never held so.
static func _on_place_of(c: Crowd, o: int, y: int) -> bool:
	if c.place[y] == Vector2.ZERO or c.group[y] == c.group[o]:
		return false
	var t: float = PushBackTouch.touch(c, y, o)
	return (c.start[y] + c.place[y]).distance_squared_to(c.start[o]) < t * t


## Whether man `i` of `c` heads for `j`: his own step `want[i]` has some part toward him.
static func _heads(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	return want[i].dot(c.start[j] - c.start[i]) > 0.0


## Whether man `i` of `c` still takes some of his own step `want[i]` after stopping short.
static func _gets_on(c: Crowd, i: int, want: PackedVector2Array) -> bool:
	return (c.pos[i] - c.start[i]).dot(want[i]) > 0.0


## Which of men `i` and `j` of `c`, in each other's way, steps aside: the one heading for the
## other when only one is (the walker goes round the man who stands), or, both heading for each
## other, the farther from his own place (the higher index when they are exactly as far, so the
## answer never hangs on the order the pair was found in); -1 when neither heads for the other.
static func _yields(c: Crowd, i: int, j: int, want: PackedVector2Array) -> int:
	var i_heads: bool = _heads(c, i, j, want)
	var j_heads: bool = _heads(c, j, i, want)
	if i_heads and j_heads:
		var i_far: float = c.place[i].length_squared()
		var j_far: float = c.place[j].length_squared()
		if i_far != j_far:
			return i if i_far > j_far else j
		return maxi(i, j)
	if i_heads:
		return i
	if j_heads:
		return j
	return -1
