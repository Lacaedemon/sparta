class_name PushBackPairs
extends RefCounted
## SoldierPushBack's pairs: the men a tick could bring into touch.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Every pair of `c` (looked up in `grid`) nearer than their touching distance plus both their
## `reach`, flat as [i0, j0, i1, j1, ...], each pair once. `span` is each man's widest touching
## distance plus twice his reach: the pair is no further apart than the larger of their two spans
## (each is at least the sum of half of each), so it is looked up from the man with the larger span
## (from the lower index on a tie), out to his span, and a man of a short span reads few cells.
## native/src/pairs.cpp is this same pass in C++: change both together.
static func _pairs(c: Crowd, grid: Grid, reach: PackedFloat32Array,
		span: PackedFloat32Array) -> PackedInt32Array:
	var native: RefCounted = NativeSim.push_back()
	if native != null:
		var found: PackedInt32Array = native.pairs(c, grid, reach, span)
		SimOps.add(SimOps.GRID_CANDIDATE, native.candidates())
		return found
	var out := PackedInt32Array()
	var seen: int = 0
	var cell: float = grid.cell
	# The crowd's and the grid's arrays, read into locals once for the cell walk below.
	var head: PackedInt32Array = grid.head
	var nxt: PackedInt32Array = grid.nxt
	var col: PackedInt32Array = grid.col
	var x0: int = grid.x0
	var y0: int = grid.y0
	var cols: int = col.size()
	var rows: int = grid.rows
	var pos: PackedVector2Array = c.pos
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	for i in range(pos.size()):
		var p: Vector2 = pos[i]
		var gi: int = group[i]
		var s: float = span[i]
		var ri: float = radius[i]
		var reach_i: float = reach[i]
		var own_touch: float = c.group_touch[gi]
		var y_lo: int = maxi(floori((p.y - s) / cell) - y0, 0)
		var y_past: int = mini(floori((p.y + s) / cell) - y0 + 1, rows)
		for x in range(maxi(floori((p.x - s) / cell) - x0, 0),
				mini(floori((p.x + s) / cell) - x0 + 1, cols)):
			if col[x] < 0:
				continue
			for k in range(col[x] + y_lo, col[x] + y_past):
				var j: int = head[k]
				while j >= 0:
					if span[j] < s or (span[j] == s and j > i):
						seen += 1
						var r: float = (own_touch if group[j] == gi else ri + radius[j]) \
								+ reach_i + reach[j]
						if p.distance_squared_to(pos[j]) <= r * r and not c.passes(i, j):
							out.append(mini(i, j))
							out.append(maxi(i, j))
					j = nxt[j]
	SimOps.add(SimOps.GRID_CANDIDATE, seen)
	return out
