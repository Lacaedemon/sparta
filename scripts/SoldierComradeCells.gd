class_name SoldierComradeCells
extends RefCounted
## The broad phase of SoldierComrades.ahead: a routed unit's men bucketed once a tick in square
## cells one herding radius (Unit.rout_herd_radius) wide, so a man measures only the men near him
## rather than every man of his unit. Exact: it hands ahead() every man who could be within the
## radius, in index order, so the comrades it finds are the full scan's.


## `unit`'s men bucketed in cells one herding radius wide: empty when the radius is not positive,
## which leaves ahead() scanning every man.
static func grid(unit: Unit) -> Dictionary:
	var cells: Dictionary = {}
	var size: float = unit.rout_herd_radius
	if size <= 0.0:
		return cells
	for j in range(unit._sim_soldier_pos.size()):
		var p: Vector2 = unit._sim_soldier_pos[j]
		var key := Vector2i(floori(p.x / size), floori(p.y / size))
		if not cells.has(key):
			cells[key] = PackedInt32Array()
		cells[key].append(j)
	return cells


## The men ahead() measures for the man at `pos`, in index order: every man of `unit` when `cells`
## is empty, else those in the cells round his. A comrade is within one radius of him, so within
## one cell of his cell; two cells each way also takes in a man whose position, sitting on a cell
## boundary, rounds into the next cell, so none is missed.
static func candidates(unit: Unit, pos: Vector2, cells: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	if cells.is_empty():
		out.resize(unit._sim_soldier_pos.size())
		for j in range(out.size()):
			out[j] = j
		return out
	var size: float = unit.rout_herd_radius
	var c := Vector2i(floori(pos.x / size), floori(pos.y / size))
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			var key := Vector2i(c.x + dx, c.y + dy)
			if cells.has(key):
				out.append_array(cells[key])
	out.sort()
	return out
