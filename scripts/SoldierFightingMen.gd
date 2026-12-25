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
## is the front noted at this tick's soldier tick (note_fronts), the one its melee strikes with,
## less the men reaped since, as forget_man drops them: a reap before or after this call leaves the
## same men. No man left steps into a dead man's place, or strikes from it, within the tick he fell
## in: the man behind him sees the gap on the next one. A unit that closed after the
## soldier tick saves the front its melee read this frame (the frame's cached read).
static func remember(unit: Unit) -> void:
	_turn_over(unit)
	var n: int = unit._sim_soldier_pos.size()
	if unit._front_tick == SoldierFlight.tick:
		unit._fighting_men = unit._front_at_act.duplicate()
	elif unit.is_engaged() and n > 0:
		unit._fighting_men = unit.engaged_soldier_indices(n).duplicate()
	else:
		unit._fighting_men = PackedInt32Array()


## Save the men of routed `unit` who fight on this battle tick (SoldierBreakOut.fights): each
## standing cornered, and under CUT each forcing his way out with a foe in his way. A man who only
## runs fights no one. The router calls it in its own tick before its men strike, so one who cuts
## down the foe in his way is saved as fighting on that tick.
## TODO(#1996): a man is a runner by what he does, which a foe sees, not by his own chosen way.
## Under CUT whether he has a foe in his way is read here off the foes' bodies as they stand in the
## router's own tick, so a foe reaped earlier in the tick, or one whose unit has already stepped,
## changes the pick with the order the units run in; he would decide it in the look, bodies still.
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


## Drop man `i` of `unit`, reaped out of its arrays, from both saved picks and from the front noted
## this tick (note_fronts), and shift the men after him down one to their new indices. The noted
## front then stands over one man fewer, so the unit's melee still strikes with it.
static func forget_man(unit: Unit, i: int) -> void:
	unit._fighting_men = _without(unit._fighting_men, i)
	unit._fighting_men_prev = _without(unit._fighting_men_prev, i)
	if unit._front_tick == SoldierFlight.tick:
		unit._front_at_act = _without(unit._front_at_act, i)
		unit._front_count -= 1


## Note each engaged unit's front at the start of this battle tick's soldier tick
## (Battle._on_soldier_tick, before the bodies step), which its melee strikes with
## (Unit.engaged_soldier_indices returns it, less the men reaped since). Snapshot state, so a seek
## between the soldier tick and the units' ticks strikes and saves the men its run did.
static func note_fronts(units: Array) -> void:
	for node in units:
		var u: Unit = node as Unit
		if u == null or u.state == Unit.State.DEAD:
			continue
		var n: int = u._sim_soldier_pos.size()
		if u.is_engaged() and n > 0:
			u._front_at_act = u.engaged_soldier_indices(n)
			u._front_count = n
			u._front_tick = SoldierFlight.tick


static func _without(men: PackedInt32Array, i: int) -> PackedInt32Array:
	var kept := PackedInt32Array()
	for j in men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	return kept
