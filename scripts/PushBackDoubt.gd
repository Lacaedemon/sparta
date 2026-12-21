class_name PushBackDoubt
extends RefCounted
## SoldierPushBack's men in doubt (PushBackFollow): who they are, and which of their steps after
## their leaders they give up.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Each man of `c` in doubt, 1 for a man: those `taken` marks, and each man who stopped short of a
## comrade (`cut`, over `pairs`) and whose step no longer carries him toward his own place
## (PushBackFollow._follow).
static func _in_doubt(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		taken: PackedByteArray) -> PackedByteArray:
	var n: int = c.pos.size()
	var doubt := taken.duplicate()
	doubt.resize(n)
	for k in range(pairs.size()):
		var m: int = pairs[k]
		if cut[k] == 1 and c.place[m] != Vector2.ZERO \
				and (c.pos[m] - c.start[m]).dot(c.place[m]) <= 0.0:
			doubt[m] = 1
	return doubt


## Whether man `m` of `c` is on his own place: it lies within one tick's step of him at his own pace
## (Crowd.pace), his way to it as man `by` reads it (Crowd.way_seen: `m` himself reads his own as he
## reads it now). The sim reads a man come to his place, or a guide to the end of his route, by the
## same step (Unit._men_formed_on_grid, SoldierKeepingGuide.arrived). A man with no place, or no
## pace of his own (INF), has none to be on, or no step to read it by.
static func _on_place(c: Crowd, m: int, delta: float, by: int) -> bool:
	var way: Vector2 = c.way_seen(m, by)
	return way != Vector2.ZERO and is_finite(c.pace[m]) and way.length() <= c.pace[m] * delta


## Whether the own place of man `m` of `c` lies under the body of a man of another unit: nearer
## than touching to where a man of another unit (one on his feet, whose men do not pass through
## his, Crowd.passes) stood when the tick began, the place laid from where `m` stood then along his
## way to it as man `by` reads it (Crowd.way_seen). The men are looked up in `grid`, out to `look`
## from the place (touching, and the steps they took since).
static func _place_taken(c: Crowd, grid: Grid, look: float, m: int, by: int) -> bool:
	var way: Vector2 = c.way_seen(m, by)
	if way == Vector2.ZERO:
		return false
	var q: Vector2 = c.start[m] + way
	for b in grid.near(q, look):
		if c.group[b] == c.group[m] or c.down[b] == 1 or c.passes(m, b):
			continue
		var t: float = PushBackTouch.touch(c, m, b)
		if q.distance_squared_to(c.start[b]) < t * t:
			return true
	return false


## Which men of `c` stand on their own places, 1 for a man: on it (_on_place), and his own step
## `want` goes toward it and no farther (give or take the roundoff in where he stands). Such a man
## only leans toward the last hair of it, so the way his step points is nobody's lane: he is neither
## meeting a comrade nor passing one. One carried off it by the speed he came with, or marching on
## past it as it moves, is walking.
static func _standing(c: Crowd, want: PackedVector2Array, delta: float) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(c.pos.size())
	for m in range(c.pos.size()):
		# On the circle whose diameter runs from him to his place, or inside it.
		var past: float = want[m].dot(want[m] - c.place[m])
		if past <= want[m].length() * PushBackTouch._roundoff(c, m) and _on_place(c, m, delta, m):
			out[m] = 1
	return out


## Each man of `c` whose step after his leader (`moved`) would bring him nearer than touching to a
## comrade of `pairs` gives it up whole (PushBackFollow._follow).
static func _give_up_steps(c: Crowd, pairs: PackedInt32Array, moved: PackedByteArray) -> void:
	var n: int = c.pos.size()
	var held := PackedByteArray()
	held.resize(n)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if moved[i] == 0 or held[i] == 1 or j == c.leader[i] or c.team[i] != c.team[j] \
					or c.down[j] == 1:
				continue
			var t: float = PushBackTouch.touch(c, i, j)
			var d_sq: float = c.pos[i].distance_squared_to(c.start[j])
			if d_sq < t * t and d_sq < c.start[i].distance_squared_to(c.start[j]):
				held[i] = 1
	for m in range(n):
		if held[m] == 1:
			c.pos[m] = c.start[m]
			c.vel[m] = Vector2.ZERO
