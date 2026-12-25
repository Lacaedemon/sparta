class_name NoWayAcross
extends RefCounted
## What a block does before water none of its men can wade, with no ford to go round by. Ordered
## over it, its officer halts it on the near side. Going at a foe beyond it, its men stop when the
## first of them reaches the depth he can wade to, rather than crowding him on into the deep.
## Nothing here acts on a map with no such water.


## Where a block at `origin` ordered to `dest` halts: `dest` when some way leads there, else the
## last point on the straight way at which its footprint (`axis`, `half`, as
## OrderFootprint.clamp_destination takes them) is clear, probing every `stride`.
static func halt_short(field: PathField, origin: Vector2, dest: Vector2, axis: Vector2,
		half: Vector2, stride: float) -> Vector2:
	if field == null or field.can_reach(origin, dest):
		return dest
	var way: Vector2 = origin.direction_to(dest)
	var halt: Vector2 = origin
	var gone: float = stride
	while gone < origin.distance_to(dest) and not field.footprint_blocked(origin + way * gone, axis, half):
		halt = origin + way * gone
		gone += stride
	return halt


## Whether `unit`, going along `dir` for `point`, has a man at the brink of water he cannot wade
## and no way round it: his next step of a body's radius would take him in.
static func at_the_brink(unit: Unit, point: Vector2, dir: Vector2) -> bool:
	var field: PathField = PathField.for_unit(unit)
	if field == null or field.can_reach(unit.position, point):
		return false
	var reach: float = unit.soldier_body_radius()
	var closed: Array[Rect2] = field.grown_block_rects(reach)
	for pos in unit._sim_soldier_pos:
		if PathField.inside_any_rect(pos + dir * reach, closed):
			return true
	return false
