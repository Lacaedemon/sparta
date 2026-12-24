class_name PushBackShoved
extends RefCounted
## SoldierPushBack's shoved men: the pairs a tick brings together that nobody could foresee.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Add to `pairs` each pair now overlapping that `pairs` lacks. `pairs` holds every pair nearer,
## where the grid stood them, than touching plus both men's `reach`; so a pair it lacks has a man
## who has since moved further than his own reach, by stopping short, giving way, contact or the
## rock. Each such man is looked up among the men where they stand now, out to his widest touching
## distance (_widest), so one man shoved far off costs nobody else a wider look; those he overlaps
## are met in the order `grid` holds them (_in_grid_order). A pair found is marked in `heat`, so the
## next pass looks at it. Returns whether any was found. `known` holds the pairs as keys, filled on
## first need. `moved` holds how far each man stands from where the grid stood him,
## kept up for the men `heat` marks as moved this pass. Nothing is looked up when nobody moved.
static func _meet_shoved(c: Crowd, grid: Grid, pairs: PackedInt32Array, known: Dictionary,
		heat: PackedByteArray, reach: PackedFloat32Array, moved: PackedFloat32Array) -> bool:
	var n: int = c.pos.size()
	var any: bool = false
	for i in range(n):
		if heat[i] == 1:
			moved[i] = c.pos[i].distance_to(grid.points[i])
		any = any or moved[i] > reach[i]
	if not any:
		return false
	var found: bool = false
	var now := Grid.new(c.pos, grid.cell)   # the men where they stand now
	for i in range(n):
		if moved[i] <= reach[i]:
			continue
		for j in _in_grid_order(_overlapping(c, now, i), grid):
			if known.is_empty():
				for k in range(0, pairs.size(), 2):
					known[pairs[k] * n + pairs[k + 1]] = true
			var key: int = mini(i, j) * n + maxi(i, j)
			if known.has(key):
				continue
			known[key] = true
			pairs.append(mini(i, j))
			pairs.append(maxi(i, j))
			heat[i] = 1
			heat[j] = 1
			found = true
	return found


## The men of `c` whose bodies overlap man `i`'s, looked up in `now` (every man where he stands). The
## look reaches a hair past touching, for the roundoff in the box it reads.
static func _overlapping(c: Crowd, now: Grid, i: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var p: Vector2 = c.pos[i]
	var widest: float = PushBackTouch._widest(c, i)
	for j in now.near(p, widest + PushBackTouch._roundoff(c, i)):
		var d_sq: float = p.distance_squared_to(now.points[j])
		if d_sq >= widest * widest or j == i or c.passes(i, j):   # the cheap test before the calls
			continue
		var t: float = PushBackTouch.touch(c, i, j)
		if d_sq < t * t:
			out.append(j)
	return out


## `men` in the order a lookup in `grid` finds them (PushBackGrid.box): by column, by row, by index.
static func _in_grid_order(men: PackedInt32Array, grid: Grid) -> PackedInt32Array:
	if men.size() < 2:
		return men
	var out := Array(men)
	out.sort_custom(func(a: int, b: int) -> bool:
		if grid.cx[a] != grid.cx[b]:
			return grid.cx[a] < grid.cx[b]
		return grid.cy[a] < grid.cy[b] if grid.cy[a] != grid.cy[b] else a < b)
	return PackedInt32Array(out)
