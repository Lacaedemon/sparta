class_name PushBackGrid
extends RefCounted
## A grid over points, in cells `cell` wide: what settle() finds each man's neighbours in.
## Deterministic: a lookup visits cells in a fixed order and each cell's points in index order.
var cell: float
var points: PackedVector2Array
var mask: int
var head := PackedInt32Array()
var nxt := PackedInt32Array()
var cx := PackedInt32Array()
var cy := PackedInt32Array()

func _init(p_points: PackedVector2Array, p_cell: float) -> void:
	points = p_points.duplicate()
	cell = maxf(p_cell, 1e-3)
	var n: int = points.size()
	var size: int = 1
	while size < n * 2:
		size <<= 1
	mask = size - 1
	head.resize(size)
	head.fill(-1)
	nxt.resize(n)
	cx.resize(n)
	cy.resize(n)
	for i in range(n - 1, -1, -1):   # so each cell lists its points in index order
		cx[i] = floori(points[i].x / cell)
		cy[i] = floori(points[i].y / cell)
		var h: int = ((cx[i] * 73856093) ^ (cy[i] * 19349663)) & mask   # _hash, with no call
		nxt[i] = head[h]
		head[h] = i
	SimOps.add(SimOps.GRID_INSERT, n)

func _hash(x: int, y: int) -> int:
	return ((x * 73856093) ^ (y * 19349663)) & mask

## The points that stood (when the grid was built) within `within` of `p` along each axis,
## and maybe a few more.
func near(p: Vector2, within: float) -> PackedInt32Array:
	return box(p - Vector2(within, within), p + Vector2(within, within))

## The points that stood (when the grid was built) in the box from `lo` to `hi`, and maybe a
## few more.
func box(lo: Vector2, hi: Vector2) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen: int = 0
	for x in range(floori(lo.x / cell), floori(hi.x / cell) + 1):
		for y in range(floori(lo.y / cell), floori(hi.y / cell) + 1):
			var j: int = head[_hash(x, y)]
			while j >= 0:
				if cx[j] == x and cy[j] == y:
					out.append(j)
					seen += 1
				j = nxt[j]
	SimOps.add(SimOps.GRID_CANDIDATE, seen)
	return out


## Every pair of `points` standing within `reach` of each other, flat as [i0, j0, i1, j1, ...]
## with i < j, found through a Grid of `reach`-wide cells. Deterministic: the order depends only
## on the points.
static func pairs_within(points: PackedVector2Array, reach: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if points.size() < 2 or reach <= 0.0:
		return out
	var grid := PushBackGrid.new(points, reach)
	var reach_sq: float = reach * reach
	for i in range(points.size()):
		for j in grid.near(points[i], reach):
			if j > i and points[i].distance_squared_to(points[j]) < reach_sq:
				out.append(i)
				out.append(j)
	return out
