class_name SoldierGiveWay
extends RefCounted
## How far a man can give way along a direction this tick, for the same-unit contact pass
## (SoldierBodies._standoff_pairs). A pair still closing splits the stopping of its closing; each
## man's share of it shrinks as the bodies behind him on that line hold him, and grows as his
## partner is held: share_i = clamp(0.5 + 0.5 * (hold_j - hold_i), 0, 1). Two bodies cannot share
## the same ground, so a man who cannot give way passes his share to the man closing on him.


## How firmly the man at `pos` is held along the unit vector `dir`, 0 to 1: the largest component
## along `dir` of the bodies he touches (`touching`, from touching(): each a bearing scaled by how
## deep the two bodies press, so a body square behind him and pressed in holds firmly, one that
## barely touches or stands side-on to the line barely), or of the inward normal of a rect of
## impassable terrain he stands against (`grown`: the rects grown by his body radius). Continuous
## in the bodies' bearings and depth, so the split moves smoothly as they shift; the terrain face,
## which is rigid, holds fully on contact.
static func hold(pos: Vector2, dir: Vector2, touching: PackedVector2Array,
		grown: Array[Rect2]) -> float:
	var h: float = 0.0
	for to_other in touching:
		h = maxf(h, to_other.dot(dir))
	for g in grown:
		h = maxf(h, terrain_hold(pos, dir, g))
	return h


## How firmly `rect` holds the man at `pos` along `dir`: 0 unless he stands on or inside it, else
## the component along `dir` of the inward normal of the face he is nearest (the face the backstop,
## SoldierBodies._keep_out_of_terrain, puts him back on). Read by containment, not by equality with
## the face: other passes (a wheel's carry, a pursuit step, a knockback) move bodies between the
## backstop and this pass, so a man left a hair inside still reads held, and a man moved off the
## face, no longer touching it, reads free.
static func terrain_hold(pos: Vector2, dir: Vector2, rect: Rect2) -> float:
	if pos.x < rect.position.x or pos.x > rect.end.x or pos.y < rect.position.y \
			or pos.y > rect.end.y:
		return 0.0
	var faces: Array = [
		[pos.x - rect.position.x, Vector2.RIGHT], [rect.end.x - pos.x, Vector2.LEFT],
		[pos.y - rect.position.y, Vector2.DOWN], [rect.end.y - pos.y, Vector2.UP],
	]
	var nearest: float = minf(minf(faces[0][0], faces[1][0]), minf(faces[2][0], faces[3][0]))
	var h: float = 0.0
	for f in faces:
		if f[0] == nearest:   # a corner is nearest two faces at once: either may hold him
			h = maxf(h, dir.dot(f[1]))
	return h


## The cell grid of `unit`'s first `n` living men (every body: settled, fighting or broken alike),
## keyed by cell of size `cell`, for touching().
static func grid(unit: Unit, n: int, cell: float) -> Dictionary:
	var cells: Dictionary = {}
	for k in range(n):
		if k < unit._sim_soldier_hp.size() and unit._sim_soldier_hp[k] <= 0.0:
			continue
		var p: Vector2 = unit._sim_soldier_pos[k]
		var ck := Vector2i(floori(p.x / cell), floori(p.y / cell))
		if not cells.has(ck):
			cells[ck] = PackedInt32Array()
		cells[ck].append(k)
	return cells


## The bodies man `i` touches: for every living man of his unit within `reach` of him (`cells`
## from grid() with cell size `reach`), the unit vector toward him scaled by how deep the two press,
## (reach - distance) / reach, the depth the pair push reads (SoldierBodies._standoff_pairs). Two on
## one spot give no bearing and are left out.
static func touching(unit: Unit, i: int, cells: Dictionary, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var p: Vector2 = unit._sim_soldier_pos[i]
	var ck := Vector2i(floori(p.x / reach), floori(p.y / reach))
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var key := Vector2i(ck.x + dx, ck.y + dy)
			if not cells.has(key):
				continue
			for k: int in cells[key]:
				var to_k: Vector2 = unit._sim_soldier_pos[k] - p
				var d: float = to_k.length()
				if k != i and d < reach and d > SoldierBodies.MIN_DIST:
					out.append(to_k / d * ((reach - d) / reach))
	return out
