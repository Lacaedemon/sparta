class_name SoldierFightingMen
extends RefCounted
## The men a unit's melee picked to strike with, saved per battle tick (SoldierFlight.tick) in a
## double buffer: Unit._fighting_men holds the pick saved on Unit._fighting_tick, and
## Unit._fighting_men_prev the one saved on the battle tick before it. The press (SoldierPress)
## reads the copy saved on the previous battle tick (last_tick), so whether the foe's unit has
## already run its own tick this frame does not change the answer.


## Save the men `unit`'s melee picked to strike with on this battle tick (the pick of
## Unit.engaged_soldier_indices), none when it made no pick; the copy saved on the tick before
## moves to the second buffer. The unit calls it at the end of its own tick. The pick is read for
## the men as they stand now: when a reap re-packed them after the pick was made this frame, it is
## made again for the men left, and when nothing picked this frame (a seek restored the unit after
## the soldier tick) an engaged unit makes it now, as the passes before the step would have.
static func remember(unit: Unit) -> void:
	var tick: int = SoldierFlight.tick
	if unit._fighting_tick != tick:
		unit._fighting_men_prev = unit._fighting_men if unit._fighting_tick == tick - 1 \
				else PackedInt32Array()
		unit._fighting_tick = tick
	var n: int = unit._sim_soldier_pos.size()
	if unit._engaged_indices_cache_frame == Engine.get_physics_frames():
		if not unit._engaged_indices_cache_engaged:
			unit._fighting_men = PackedInt32Array()
		elif unit._engaged_indices_cache_count == n:
			unit._fighting_men = unit._engaged_indices_cache.duplicate()
		else:
			unit._fighting_men = unit.engaged_soldier_indices(n, false)
	elif unit.is_engaged() and n > 0:
		unit._fighting_men = unit.engaged_soldier_indices(n).duplicate()
	else:
		unit._fighting_men = PackedInt32Array()


## The men `unit` saved on the battle tick before this one (SoldierFlight.tick - 1), whether or not
## it has saved this tick's yet; none when it saved nothing then.
static func last_tick(unit: Unit) -> PackedInt32Array:
	var tick: int = SoldierFlight.tick
	if unit._fighting_tick == tick - 1:
		return unit._fighting_men
	if unit._fighting_tick == tick:
		return unit._fighting_men_prev
	return PackedInt32Array()


## Drop man `i` of `unit`, reaped out of its arrays, from both saved picks, and shift the men
## after him down one to their new indices.
static func forget_man(unit: Unit, i: int) -> void:
	unit._fighting_men = _without(unit._fighting_men, i)
	unit._fighting_men_prev = _without(unit._fighting_men_prev, i)


static func _without(men: PackedInt32Array, i: int) -> PackedInt32Array:
	var kept := PackedInt32Array()
	for j in men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	return kept
