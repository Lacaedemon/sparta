class_name SoldierRoutReach
extends RefCounted
## Which of a fighting unit's men strike a routed one. A routed unit is no formation: its men run
## each on his own and may pass any side of the block fighting them, down its flank or along its
## rear, where the block's engaged front (Unit.engaged_soldier_indices) cannot reach. So every man
## of the block with a runner within his own reach strikes him, as he would any foe in reach,
## wherever he stands in the block (UnitCombat.strike).


## The body indices of `attacker`'s men with a body of `router` within their reach
## (Unit.soldier_reach) and an arm free to strike him (SoldierBlowReady), in ascending order.
static func men_in_reach(attacker: Unit, router: Unit) -> PackedInt32Array:
	var out := PackedInt32Array()
	if router._sim_soldier_pos.is_empty():
		return out
	var reach: float = attacker.soldier_reach()
	var reach_sq: float = reach * reach
	# A man outside the box round the runners, grown by his reach, has none in reach.
	var box := Rect2(router._sim_soldier_pos[0], Vector2.ZERO)
	for p in router._sim_soldier_pos:
		box = box.expand(p)
	box = box.grow(reach)
	for i in range(attacker._sim_soldier_pos.size()):
		var pos: Vector2 = attacker._sim_soldier_pos[i]
		if not SoldierBlowReady.ready(attacker, i) or not _in_box(box, pos):
			continue
		for p in router._sim_soldier_pos:
			if pos.distance_squared_to(p) <= reach_sq:
				out.push_back(i)
				break
	return out


## Whether `p` lies in `box`, its edges included (Rect2.has_point leaves the far edges out).
static func _in_box(box: Rect2, p: Vector2) -> bool:
	return p.x >= box.position.x and p.y >= box.position.y and p.x <= box.end.x and p.y <= box.end.y
