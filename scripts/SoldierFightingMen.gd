class_name SoldierFightingMen
extends RefCounted
## The men a unit's melee picked to strike with, saved per battle tick (SoldierFlight.tick) in a
## double buffer: Unit._fighting_men holds the pick saved on Unit._fighting_tick, and
## Unit._fighting_men_prev the one saved on the battle tick before it. The press (SoldierPress)
## reads the copy saved on the previous battle tick (last_tick), so whether the foe's unit has
## already run its own tick this frame does not change the answer.


## Save the men `unit`'s melee picked to strike with on this battle tick, none when it made no
## pick; the copy saved on the tick before moves to the second buffer. The unit calls it at the end
## of its own tick. A man fights while his unit is engaged and he stands in its engaged front
## (Unit.engaged_soldier_indices): that is what a foe beside him sees (SoldierPress), whichever pass
## last read the front this frame. So the pick is the front last read this frame when one was read,
## with the men reaped since that read dropped as forget_man drops them (only those: a reap before
## the read is already out of it), so for one read a reap before or after this call leaves the same
## men; and an engaged unit that no pass read this frame (the passes before the step skip some
## units, a seek restores units after the soldier tick, and a unit can close after a pass read it
## unengaged) reads it now. A read made after a reap,
## the unit's own strike or this call's, is over the men left alive where they stand, and can take in
## the next man nearest the foe: that read is the front its men strike with this frame.
static func remember(unit: Unit) -> void:
	_turn_over(unit)
	var frame: int = Engine.get_physics_frames()
	var n: int = unit._sim_soldier_pos.size()
	# A read this frame made while the unit was not yet engaged is no read of its engaged front.
	if unit._engaged_indices_cache_frame == frame and unit._engaged_indices_cache_engaged:
		var men: PackedInt32Array = unit._engaged_indices_cache.duplicate()
		if unit._reaped_frame == frame:
			for k in range(unit._engaged_indices_cache_reaps, unit._reaped_men.size()):
				men = _without(men, unit._reaped_men[k])
		unit._fighting_men = men
	elif unit.is_engaged() and n > 0:
		unit._fighting_men = unit.engaged_soldier_indices(n).duplicate()
	else:
		unit._fighting_men = PackedInt32Array()


## Save the men of routed `unit` who fight on this battle tick (SoldierBreakOut.fights): each
## standing cornered, and under CUT each forcing his way out with a foe in his way. A man who only
## runs fights no one. The router calls it at the end of its own tick, as remember.
## TODO(#1996): a man is a runner by what he does (running, not fighting), which a foe sees, not by
## his own chosen way.
static func remember_routed(unit: Unit) -> void:
	_turn_over(unit)
	var men := PackedInt32Array()
	var grown: Array[Rect2] = []
	if unit.cornered == SoldierBreakOut.Mode.CUT:   # only a man forcing his way out reads the rock
		grown = GrownRock.grown_rock(unit)
	for j in range(mini(unit._sim_flight_dir.size(), unit._sim_soldier_pos.size())):
		if SoldierBreakOut.fights(unit, j, unit._sim_flight_dir[j], grown):
			men.push_back(j)
	unit._fighting_men = men


## On the first save of a battle tick, move the pick saved on the tick before to the second buffer
## (none when the last save was older).
static func _turn_over(unit: Unit) -> void:
	var tick: int = SoldierFlight.tick
	if unit._fighting_tick != tick:
		unit._fighting_men_prev = unit._fighting_men if unit._fighting_tick == tick - 1 \
				else PackedInt32Array()
		unit._fighting_tick = tick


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
## after him down one to their new indices; note him as reaped this frame (Unit._reaped_men), for a
## pick made before the reap and saved after it (remember).
static func forget_man(unit: Unit, i: int) -> void:
	unit._fighting_men = _without(unit._fighting_men, i)
	unit._fighting_men_prev = _without(unit._fighting_men_prev, i)
	var frame: int = Engine.get_physics_frames()
	if unit._reaped_frame != frame:
		unit._reaped_frame = frame
		unit._reaped_men = PackedInt32Array()
	unit._reaped_men.push_back(i)


static func _without(men: PackedInt32Array, i: int) -> PackedInt32Array:
	var kept := PackedInt32Array()
	for j in men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	return kept
