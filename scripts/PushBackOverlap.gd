class_name PushBackOverlap
extends RefCounted
## SoldierPushBack's overlap reading, for the state dump.

## The deepest any standing man of `unit` stands inside the touching distance of another standing
## body of `units` (his own unit's included, a unit whose men pass through his left out), in wu:
## 0 when no body overlaps his. For the state
## dump. A man lying felled is under the press, not in it (see the class doc), so he is left out;
## a man getting up under a comrade counts from the tick he stands.
static func deepest_overlap(unit: Unit, units: Array) -> float:
	var deepest: float = 0.0
	var mine: PackedVector2Array = unit._sim_soldier_pos
	if mine.is_empty():
		return 0.0
	var own: float = PushBackUnits.same_unit_touch(unit)
	var r: float = unit.soldier_body_radius()
	var lo: Vector2 = mine[0]
	var hi: Vector2 = mine[0]
	for p in mine:
		lo = lo.min(p)
		hi = hi.max(p)
	for o in units:
		var u := o as Unit
		if u == null or u.tier == FormationTier.FAR or u._sim_soldier_pos.is_empty():
			continue
		if u != unit and unit._friendly_target_paired_with(u):
			continue   # their men pass through each other (PushBackCrowd.group_free)
		var reach: float = own if u == unit else r + u.soldier_body_radius()
		var box := Rect2(lo, hi - lo).grow(reach)
		for b in range(u._sim_soldier_pos.size()):
			var q: Vector2 = u._sim_soldier_pos[b]
			if not box.has_point(q) or _lies(u, b):
				continue
			for a in range(mine.size()):
				if u == unit and a >= b:
					break
				if _lies(unit, a):
					continue
				var d: float = mine[a].distance_to(q)
				if d < reach:
					deepest = maxf(deepest, reach - d)
	return deepest


## Whether man `i` of `unit` lies felled.
static func _lies(unit: Unit, i: int) -> bool:
	return i < unit._sim_prone.size() and unit._sim_prone[i] > 0.0
