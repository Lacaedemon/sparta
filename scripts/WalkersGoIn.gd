class_name WalkersGoIn
## The men a hold-ground about-face sends round their own flank come back in to their rank one
## behind another. The first of them has the empty end of the rank before him. If he stopped in the
## outermost place he would shut the next man out of the place inside it, so he goes on in to the
## empty place beyond his own, and the man still on his way round takes the one he leaves. Each
## looks no further than the next place in, a place at a time.


## Let the walkers of `unit` trade places as they come in, while the hold that sends them round is
## on.
static func step(unit: Unit) -> void:
	var n: int = unit.soldiers
	var square: bool = unit.in_square()
	var perm: PackedInt32Array = \
			unit._sim_soldier_square_slot if square else unit._sim_soldier_row_slot
	var walkers: PackedByteArray = unit._sim_soldier_reflect_walker
	if walkers.size() != n or perm.size() != n or unit._sim_soldier_pos.size() != n \
			or not walkers.has(1) or not unit._reform_holding():
		return
	var places: PackedVector2Array = unit.formation_slots(n, false, false)
	var ang: float = unit.soldier_block_world_angle()
	var here := PackedVector2Array()
	here.resize(n)
	for i in range(n):
		if walkers[i] == 0:
			continue
		here[i] = (unit._sim_soldier_pos[i] - unit.position).rotated(-ang)
		if unit._formation_mirror_x:
			here[i].x = -here[i].x
	var traded: PackedInt32Array = trade(perm, walkers, here, places, unit.formation_files(n),
			unit.file_pitch_wu())
	if square:
		unit._sim_soldier_square_slot = traded
	else:
		unit._sim_soldier_row_slot = traded


## `perm` after each walker who has come level with his rank, and stands outside his place, has
## taken the next place in from a walker who has not come level with it yet. `here` and `places` are
## each man's body and place in the block's frame, x along the ranks and y from its middle.
static func trade(perm: PackedInt32Array, walkers: PackedByteArray, here: PackedVector2Array,
		places: PackedVector2Array, files: int, spacing: float) -> PackedInt32Array:
	var out: PackedInt32Array = perm.duplicate()
	var taken := {}
	for i in range(out.size()):
		if walkers[i] == 0 or taken.has(i) or not is_round(here[i], places[i], spacing):
			continue
		var side: int = int(signf(places[i].x))
		if here[i].x * side <= places[i].x * side:
			continue
		var j: int = out.find(out[i] - side)
		if j < 0 or taken.has(j) or walkers[j] == 0 or out[j] / files != out[i] / files \
				or places[j].x * side <= 0.0 or is_round(here[j], places[j], spacing):
			continue
		var mine: int = out[i]
		out[i] = out[j]
		out[j] = mine
		taken[i] = true
		taken[j] = true
	return out


## Has a man come down the side as far as his own rank? He walks from the far end of the block, so
## a step too far is still round. Half a pitch is the edge of the place itself.
static func is_round(here: Vector2, place: Vector2, spacing: float) -> bool:
	return (place.y - here.y) * signf(place.y) < spacing * 0.5
