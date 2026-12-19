class_name FileFollowsOn
## A man of a marching file who has been held up, while the men behind him went on past, cannot get
## back to his place through them: bodies do not pass through each other, and the file stands shut
## before him. He follows on behind the man now in front of him instead. The two trade ranks, so the
## man ahead takes the place ahead, and so on up the file, a man at a time, until the file stands in
## the order its men walk in. No source we hold says what a file does here; that a man who cannot
## come to his place follows the man before him is the sim's reading (PushBackFollow reads a man in
## doubt the same way). A block standing still, at a drill or fighting keeps its ranks: there a man may
## have to pass a comrade of his file on purpose (the countermarch, the duplicatio).


## Let the men of `unit` trade ranks where a file has got out of its order on the march, each by where
## he, his comrade and their places stood last tick.
static func step(unit: Unit, delta: float) -> void:
	var n: int = unit.soldiers
	var places: PackedVector2Array = unit._step_slots_for_couple
	if not unit.has_move_target or unit.state != Unit.State.MOVING or unit.is_engaged() \
			or unit.explicatio_drill_active() or unit.in_square() \
			or not unit._effective_file_major_reform() or places.size() != n \
			or unit._sim_soldier_pos.size() != n or unit._sim_soldier_file.size() != n \
			or unit._sim_soldier_rank.size() != n:
		return
	var a_step: float = unit.jog_speed * delta
	var ranks: PackedInt32Array = trade(unit._sim_soldier_file, unit._sim_soldier_rank,
			unit._sim_soldier_pos, places, 2.0 * unit.soldier_body_radius() + a_step, a_step)
	if ranks != unit._sim_soldier_rank:
		unit._sim_soldier_rank = ranks
		unit.note_file_assignment_changed()


## `ranks` after each man not yet within `a_step` of his place has traded with a man of his file who
## touches him (stands within `touch`), stands between him and his place, and has his own place on the
## near side of it. Each man trades once.
static func trade(files: PackedInt32Array, ranks: PackedInt32Array, here: PackedVector2Array,
		places: PackedVector2Array, touch: float, a_step: float) -> PackedInt32Array:
	var out: PackedInt32Array = ranks.duplicate()
	var taken := {}
	var men := {}   # file -> its men
	for i in range(files.size()):
		men.get_or_add(files[i], []).append(i)
	for i in range(ranks.size()):
		var way: Vector2 = places[i] - here[i]
		if taken.has(i) or way.length_squared() <= a_step * a_step:
			continue
		for j: int in men[files[i]]:
			var apart: Vector2 = here[j] - here[i]
			if j == i or taken.has(j) \
					or apart.length_squared() > touch * touch or apart.dot(way) <= 0.0 \
					or (places[i] - places[j]).dot(apart) <= 0.0:
				continue
			out[i] = ranks[j]
			out[j] = ranks[i]
			taken[i] = true
			taken[j] = true
			break
	return out
