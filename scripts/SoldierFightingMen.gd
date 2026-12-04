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
## (Unit.engaged_soldier_indices): that is what a foe beside him sees (SoldierPress). So the pick
## is the front the unit stood in as the units began to act this frame (note_fronts), less the men
## reaped since, as forget_man drops them: a reap before or after this call leaves the same men,
## and no man left is promoted into a dead man's place. A unit that closed later in the frame
## reads its engaged front now, over the men left alive where they stand.
static func remember(unit: Unit) -> void:
	_turn_over(unit)
	var n: int = unit._sim_soldier_pos.size()
	if unit._front_frame == Engine.get_physics_frames():
		unit._fighting_men = unit._front_at_act.duplicate()
	elif unit.is_engaged() and n > 0:
		unit._fighting_men = unit.engaged_soldier_indices(n, false)
	else:
		unit._fighting_men = PackedInt32Array()


## Save the men of routed `unit` who fight on this battle tick (SoldierBreakOut.fights): each
## standing cornered, and under CUT each forcing his way out with a foe in his way. A man who only
## runs fights no one. The router calls it at the end of its own tick, as remember.
## TODO(#1996): a man is a runner by what he does (running, not fighting), which a foe sees, not by
## his own chosen way. Under CUT whether he has a foe in his way is read here off the foes' bodies
## as they stand at the end of the router's own tick, so a foe reaped earlier in the tick, or one
## whose unit has already stepped, changes the pick with the order the units run in; the look,
## while the bodies stand still, is where he would decide it.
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
## after him down one to their new indices, and from the front noted this frame (note_fronts).
static func forget_man(unit: Unit, i: int) -> void:
	unit._fighting_men = _without(unit._fighting_men, i)
	unit._fighting_men_prev = _without(unit._fighting_men_prev, i)
	if unit._front_frame == Engine.get_physics_frames():
		unit._front_at_act = _without(unit._front_at_act, i)


## Note each engaged unit's front as the units begin to act this frame (Battle._physics_process,
## before the orders, the far-tier combat and the units' own ticks), read afresh over the men where
## they stand rather than from the frame's cache: a seek restores units at this point with that
## cache empty, so a cached read would give a restored run other men than the run it replays.
static func note_fronts(units: Array) -> void:
	var frame: int = Engine.get_physics_frames()
	for node in units:
		var u: Unit = node
		var n: int = u._sim_soldier_pos.size()
		if u.is_engaged() and n > 0:
			u._front_at_act = u.engaged_soldier_indices(n, false)
			u._front_frame = frame


static func _without(men: PackedInt32Array, i: int) -> PackedInt32Array:
	var kept := PackedInt32Array()
	for j in men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	return kept
