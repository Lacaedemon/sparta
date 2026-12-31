class_name PushBackLanes
extends RefCounted
## SoldierPushBack's lanes: comrades meeting, passing, or keeping a file's order.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Whether comrades `i` and `j` of `c` are coming down each other's lane, as `i` reads it from his
## own step `want` and `j`'s step as he saw him going on the last tick, `saw`: passing each other
## (the two steps have opposed parts), each still ahead of the other along the line of their
## travel (the steps' difference), and nearer across it than touching, but not yet touching:
## once they touch, one was shoved or pressed into the other, and that is pushed back against, not
## passed. Until one has stepped out of the other's lane they are in each other's way, however
## they slide.
static func _in_lane(c: Crowd, i: int, j: int, want: PackedVector2Array,
		saw: PackedVector2Array) -> bool:
	if want[i].dot(saw[j]) >= 0.0:
		return false
	var t: float = PushBackTouch.touch(c, i, j)
	if c.start[i].distance_squared_to(c.start[j]) <= t * t:
		return false
	var travel: Vector2 = want[i] - saw[j]
	var t_len: float = travel.length()
	if t_len <= 0.0:
		return false
	travel /= t_len
	var apart: Vector2 = c.start[j] - c.start[i]
	var along: float = apart.dot(travel)
	if along <= 0.0:
		return false
	return (apart - travel * along).length() < t


## Whether men `i` and `j` of `c` are coming at each other, so that neither slides along the
## other (_stop_short): their own steps `want` run against each other, each steps toward the
## other, and each stands in the other's lane (nearer across his own heading than their bodies'
## touching distance). A man whose own way already clears the other's body is passing him, and
## a man crossing the other's way at right angles walks on past his shoulder: each slides along.
static func _meeting(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	var apart: Vector2 = c.start[j] - c.start[i]
	var t: float = PushBackTouch.touch(c, i, j)
	return want[i].dot(want[j]) < 0.0 and want[i].dot(apart) > 0.0 and want[j].dot(apart) < 0.0 \
			and absf(apart.cross(want[i].normalized())) < t \
			and absf(apart.cross(want[j].normalized())) < t


## Where man `i` of `c`, meeting comrade `j` (_meeting), comes to: along his own step, which ends at
## `walked`, until the two touch, `j` taking his own step the while. No way along it when they touch
## already (PushBackStopShort._stop_short).
static func _up_to(c: Crowd, i: int, j: int, walked: PackedVector2Array) -> Vector2:
	var apart: Vector2 = c.start[i] - c.start[j]
	var mine: Vector2 = walked[i] - c.start[i]
	var both: Vector2 = mine - (walked[j] - c.start[j])
	return c.start[i] + mine * PushBackWedge._share_before(apart, both,
			minf(PushBackTouch.touch(c, i, j), apart.length()))


## Whether man `y` of `c`, who would step aside for comrade `o`, keeps behind him instead: the two
## stand in one file of one unit (Crowd.file), and their places lie in the order the two men stand
## (y's place on his own side of o's, read along the line from him to o). A file keeps its order
## (Asclepiodotus, Tactics 2.6, as SoldierKeepingPlan reads it), so a man waits on the man of his
## file between him and his place rather than going round him, whichever way the file walks,
## forward or stepping back. A man out of his order in the file, standing in front of a man whose
## place is before his (a man of an interval coming back down it past the men who stayed, in the
## duplicatio), has to pass him to reach his place, and does, as any two comrades do. Nor does he
## wait on a man of his file whom his own way along the file leaves behind him: that man stands at
## his shoulder as the two come into the file from beside it, and there is nobody before him to wait
## on. A man who stands on his place when a blow or a push sets him moving has nowhere to go: he
## would have to leave his place to go round a man of his file, so he waits on each of them, before
## him or behind him, who does not have to pass him. A man with no place to go to (a routed man)
## stands in no file (Crowd.file), so he waits on nobody.
static func _keeps_behind(c: Crowd, y: int, o: int) -> bool:
	if c.group[y] != c.group[o] or c.file[y] < 0 or c.file[y] != c.file[o]:
		return false
	var toward: Vector2 = c.start[o] - c.start[y]
	var places: Vector2 = (c.start[y] + c.place[y]) - (c.start[o] + c.place[o])
	return places.dot(toward) < 0.0 and c.place[y].dot(places) <= 0.0
