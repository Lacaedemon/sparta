class_name SoldierFightingMen
extends RefCounted
## The men a unit's melee picked to strike with on its last tick (Unit._fighting_men), which a
## foe man next to one of them sees fighting (SoldierPress).


## Save the men `unit`'s melee picked to strike with this tick (Unit.engaged_soldier_indices'
## pick), none when it made no pick. The unit calls it at the end of its own tick, once every pass
## that could make the pick has run, and the press reads it on the next.
static func remember(unit: Unit) -> void:
	if unit._engaged_indices_cache_frame == Engine.get_physics_frames() \
			and unit._engaged_indices_cache_engaged:
		unit._fighting_men = unit._engaged_indices_cache.duplicate()
	else:
		unit._fighting_men = PackedInt32Array()


## Drop man `i` of `unit`, reaped out of its arrays, from the men who fought last tick, and
## shift the men after him down one to their new indices.
static func forget_man(unit: Unit, i: int) -> void:
	if unit._fighting_men.is_empty():
		return
	var kept := PackedInt32Array()
	for j in unit._fighting_men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	unit._fighting_men = kept
