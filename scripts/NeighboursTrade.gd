class_name NeighboursTrade
## Two men of a block re-forming on other files, or on the march, each in the other's way, trade
## places instead of pushing past each other. Bodies do not pass through each other, so the men who
## come in first along a rank shut it to the ones behind them, who may have to go further in: they
## stand pressed against comrades who are as stuck as they are, and nobody gets to his place. A man
## there takes the place of the comrade before him, who takes his. It is the rule of WalkersGoIn, for
## any two neighbours. On the march it lets a block re-square its files as it walks, and a man
## held up while his file went on past him follow on behind it. No source we hold says what men do
## here: it is the sim's reading. A block standing still with no re-form on, at a drill or fighting
## keeps its places: there a man may have to pass a comrade on purpose (the countermarch, the
## duplicatio).


## Let the men of `unit` trade places while the hold re-forms it on other files or it marches to an
## order, each by where he, his comrade and their places stood last tick. A comrade is a neighbour out
## to the distance men stand apart in the ranks: one already in his place holds a gap a body wide shut
## without being touched.
static func step(unit: Unit, delta: float) -> void:
	var n: int = unit.soldiers
	var places: PackedVector2Array = unit._step_slots_for_couple
	var reforming: bool = unit._reform_holding() \
			and unit.active_leaf().reform_settle_eps == Unit.REFORM_SETTLE_EPS_RESHAPE
	var marching: bool = unit.has_move_target and unit.state == Unit.State.MOVING
	if not (reforming or marching) \
			or unit.state == Unit.State.FIGHTING or unit.is_engaged() \
			or unit.explicatio_drill_active() or unit.in_square() \
			or not unit._effective_file_major_reform() or places.size() != n \
			or unit._sim_soldier_pos.size() != n or unit._sim_soldier_file.size() != n \
			or unit._sim_soldier_rank.size() != n:
		return
	var a_step: float = unit.jog_speed * delta
	var near: float = maxf(2.0 * unit.soldier_body_radius(), unit.file_pitch_wu()) + a_step
	var whose: PackedInt32Array = trade(unit._sim_soldier_pos, places, near, a_step)
	if whose.is_empty():
		return
	var files: PackedInt32Array = unit._sim_soldier_file.duplicate()
	var ranks: PackedInt32Array = unit._sim_soldier_rank.duplicate()
	for i in range(n):
		files[i] = unit._sim_soldier_file[whose[i]]
		ranks[i] = unit._sim_soldier_rank[whose[i]]
	unit._sim_soldier_file = files
	unit._sim_soldier_rank = ranks
	unit.note_file_assignment_changed()


## Whose place each man takes: his own, or that of a man within `near` of him who stands on his way to
## it, when the two of them are nearer their places, taken together, for the trade (the squares of the
## distances add up to less). A man within `a_step` of his place asks nobody. Each man trades once.
## Empty when nobody trades.
static func trade(here: PackedVector2Array, places: PackedVector2Array, near: float,
		a_step: float) -> PackedInt32Array:
	var grid := PushBackGrid.new(here, near)
	var whose := PackedInt32Array(range(here.size()))
	var traded := {}
	for i in range(here.size()):
		var way: Vector2 = places[i] - here[i]
		if traded.has(i) or way.length_squared() <= a_step * a_step:
			continue
		var by: PackedInt32Array = grid.near(here[i], near)
		by.sort()
		for j in by:
			var apart: Vector2 = here[j] - here[i]
			if j == i or traded.has(j) or apart.length_squared() > near * near \
					or apart.dot(way) <= 0.0 or (places[i] - places[j]).dot(apart) <= 0.0:
				continue
			whose[i] = j
			whose[j] = i
			traded[i] = true
			traded[j] = true
			break
	return PackedInt32Array() if traded.is_empty() else whose
