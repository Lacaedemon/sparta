class_name PushBackGrid
extends RefCounted
## A grid over points, in cells `cell` wide: what settle() finds each man's neighbours in.
## Deterministic: a lookup visits cells in a fixed order and each cell's points in index order.
var cell: float
var points: PackedVector2Array
## The cells a point lies in span the columns from `x0` and the `rows` rows from `y0`. Per column, the
## index in `head` of its first cell, -1 for a column no point lies in.
var x0: int = 0
var y0: int = 0
var rows: int = 0
var col := PackedInt32Array()
## Per cell of those columns, its first point (-1 for none); per point, the next of its cell.
var head := PackedInt32Array()
var nxt := PackedInt32Array()
var cx := PackedInt32Array()
var cy := PackedInt32Array()

func _init(p_points: PackedVector2Array, p_cell: float) -> void:
	points = p_points.duplicate()
	cell = maxf(p_cell, 1e-3)
	var n: int = points.size()
	SimOps.add(SimOps.GRID_INSERT, n)
	if n == 0:
		return
	nxt.resize(n)
	cx.resize(n)
	cy.resize(n)
	var lo: Vector2 = points[0]
	var hi: Vector2 = points[0]
	for i in range(n):
		lo = lo.min(points[i])
		hi = hi.max(points[i])
	x0 = floori(lo.x / cell)
	y0 = floori(lo.y / cell)
	rows = floori(hi.y / cell) - y0 + 1
	col.resize(floori(hi.x / cell) - x0 + 1)
	col.fill(-1)
	var cells: int = 0
	for i in range(n):
		cx[i] = floori(points[i].x / cell)
		cy[i] = floori(points[i].y / cell)
		if col[cx[i] - x0] < 0:
			col[cx[i] - x0] = cells
			cells += rows
	head.resize(cells)
	head.fill(-1)
	for i in range(n - 1, -1, -1):   # so each cell lists its points in index order
		var k: int = col[cx[i] - x0] + cy[i] - y0
		nxt[i] = head[k]
		head[k] = i

## The points that stood (when the grid was built) within `within` of `p` along each axis,
## and maybe a few more.
## native/src/ copies this in C++ (native/README.md): change both together.
func near(p: Vector2, within: float) -> PackedInt32Array:
	return box(p - Vector2(within, within), p + Vector2(within, within))

## The points that stood (when the grid was built) in the box from `lo` to `hi`, and maybe a
## few more.
## native/src/ copies this in C++ (native/README.md): change both together.
func box(lo: Vector2, hi: Vector2) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen: int = 0
	var y_lo: int = maxi(floori(lo.y / cell) - y0, 0)
	var y_past: int = mini(floori(hi.y / cell) - y0 + 1, rows)
	for x in range(maxi(floori(lo.x / cell) - x0, 0), mini(floori(hi.x / cell) - x0 + 1, col.size())):
		if col[x] < 0:
			continue
		for k in range(col[x] + y_lo, col[x] + y_past):
			var j: int = head[k]
			while j >= 0:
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
