class_name PushBackSidestep
extends RefCounted
## SoldierPushBack's sidestep: a man steps out of a comrade's way.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The way man `i` of `c` is going, as a unit vector: toward his own place, or for a man with no
## place given, along his own step `want[i]`; zero for a man going nowhere.
static func _way(c: Crowd, i: int, want: PackedVector2Array) -> Vector2:
	var w: Vector2 = c.place[i] if c.place[i] != Vector2.ZERO else want[i]
	var w_len: float = w.length()
	return w / w_len if w_len > 0.0 else Vector2.ZERO


## Man `y` of `c` sidesteps out of comrade `o`'s way, at right angles to the line between them,
## at his walking pace (his own step's length for a man with no pace given). He steps away from
## `o`'s line, the line `o` walks along (his step `steps[o]`), on the side of it he stands on,
## so each tick of the encounter reads the same side off where the two stand; for an `o` standing
## still, or a `y` square on `o`'s line, to the side his own way (_way) leans to from the line to
## `o`. A side that takes him back from his own way is no way round: he goes round `o` on the other
## side, the side his way leans to, instead. Neither holding there nor stepping back would end it:
## an `o` creeping onto a place that `y` stands on is held off it by `y`, and a man stepping back
## off the line of a man who keeps coming steps back again every tick. Square on both, he steps
## to his right ("keep right": a convention of the game, not a drill rule from the sources;
## hoplite lines drifting right, Thucydides 5.71, are battle, not drill, and do not source it). He
## takes the whole sidestep or none: a side where it would bring him nearer than touching to any
## other man, or into rock, is given up, for the other side only when he stands square, and with
## no side open he holds. But where `o` and another standing man of `o`'s unit close his way between
## them, he goes along their row instead (PushBackAlongRow). `y`'s step is read in `want`, `o`'s in `steps` (the step `y` saw him
## taking; or, read by `o` of `y`, the other way round), and both men as they stood when the tick
## began. Returns the sidestep, from where he began the tick; zero when he holds.
static func _sidestep(c: Crowd, grid: Grid, look: float, y: int, o: int,
		want: PackedVector2Array, steps: PackedVector2Array, delta: float) -> Vector2:
	var apart: Vector2 = c.start[o] - c.start[y]
	var d: float = apart.length()
	if d <= SoldierPushBack.COINCIDENT:
		return Vector2.ZERO
	var side: Vector2 = Vector2(-apart.y, apart.x) / d   # his right, facing `o`, in the y-down frame
	var lean: float = 0.0
	if steps[o] != Vector2.ZERO:
		var lane: Vector2 = steps[o].normalized()
		var off: Vector2 = c.start[y] - c.start[o]
		lean = side.dot(off - lane * off.dot(lane))   # which side of o's line he stands on
		if absf(lean) <= PushBackTouch._roundoff(c, y):
			lean = 0.0
	var way: Vector2 = _way(c, y, want)
	if lean == 0.0:
		lean = side.dot(way)   # o standing, or y square on o's line: the side his own way leans to
	var square: bool = lean == 0.0   # square on the line: either side will do
	if lean < 0.0:
		side = -side
	if side.dot(way) < 0.0:
		side = -side   # back from his own way is no way round: round o on the side his way leans to
	var length: float = want[y].length()
	var far: float = c.pace[y] * delta if is_finite(c.pace[y]) else length
	if far <= 0.0:
		return Vector2.ZERO
	var next: int = PushBackAlongRow.closes_with(c, grid, look, y, o, way)
	if next >= 0:
		return PushBackAlongRow.step(c, grid, look, y, o, next, way, far)
	for attempt in range(2 if square else 1):
		var s: Vector2 = side if attempt == 0 else -side
		if _side_open(c, grid, look, y, o, s * far):
			return s * far
	return Vector2.ZERO


## Whether man `y` of `c` can take the whole sidestep `s` from where he began the tick: it brings
## him no nearer than touching to any man but `o` (looked up in `grid`, out to `look` beyond the
## sidestep), as they stood when the tick began, and not into rock.
static func _side_open(c: Crowd, grid: Grid, look: float, y: int, o: int, s: Vector2) -> bool:
	var q: Vector2 = c.start[y] + s
	if c.holds[y] == 1 and PathField.inside_any_rect(q, c.group_grown[c.group[y]]):
		return false
	for b in grid.near(c.start[y], look + s.length()):
		if b == y or b == o or c.down[b] == 1 or c.passes(y, b):
			continue
		var t: float = PushBackTouch.touch(c, y, b)
		if q.distance_squared_to(c.start[b]) < t * t \
				and q.distance_squared_to(c.start[b]) < c.start[y].distance_squared_to(c.start[b]):
			return false   # it would take him into b's room, nearer than he stood
	return true
