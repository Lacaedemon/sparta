class_name FallBackLanes
extends RefCounted
## How the men whose files fall back behind the middle ones, or come up again (FilesFallBack), keep clear
## of the men who go on, since bodies are solid. One falling back stays in the lane his file marched in
## until he sees the last man of the file he goes behind past him, and only then steps in behind. One
## coming up steps out from behind that file at his own depth, and only then goes up. No source tells
## how the men went: it is the sim's own reading.


## How many men of each file of `unit` are not of those who fell back at `level`: the men ahead of them.
static func ahead(unit: Unit, level: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(unit._file_assignment_files)
	for i in range(unit._fell_back.size()):
		if unit._fell_back[i] < level:
			out[unit._sim_soldier_file[i]] += 1
	return out


## The places `slots` of the men of `unit` (its grid's own frame), with those who are still in the way
## of the middle files sent along their lanes. All as it is where no files fall back or come up.
static func places(unit: Unit, slots: PackedVector2Array) -> PackedVector2Array:
	var n: int = slots.size()
	if unit._fell_back.size() != n or unit._sim_soldier_file.size() != n or not unit.couple_transit_active(n):
		return slots
	var men: PackedVector2Array = unit._slot_frame_positions(n)
	if men.is_empty():
		return slots
	var up: bool = unit._coming_up_from > 0
	var level: int = unit._fronts_before.size() + (1 if up else 0)
	var files: int = unit._file_assignment_files if up else unit._fronts_before[-1]
	var on: int = unit._coming_up_from if up else unit._file_assignment_files
	var left: int = (files - on) / 2
	var front: PackedInt32Array = ahead(unit, level)
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var body: float = 2.0 * unit.soldier_body_radius()
	var out := slots.duplicate()
	for i in range(n):
		if unit._fell_back[i] != level:
			continue
		var f: int = unit._sim_soldier_file[i]
		if up:
			if absf(men[i].x - slots[i].x) > unit.file_pitch_wu() - body:
				var behind: int = f + left if f < left else f - (files - on) + left
				out[i].y += front[behind] * unit.rank_pitch_wu()
		elif men[i].y < slots[i].y - (ranks[i] - front[f] + 1) * unit.rank_pitch_wu() + body:
			out[i].x += (-left if f < left else files - on - left) * unit.file_pitch_wu()
	return out
