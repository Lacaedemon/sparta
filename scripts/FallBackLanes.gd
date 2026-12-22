class_name FallBackLanes
extends RefCounted
## How the men whose files fall back behind the middle ones, or come up again (FilesFallBack), keep clear
## of the men who go on, since bodies are solid. One falling back stays in the lane his file marched in
## until he sees the last man of the file he goes behind past him, and only then steps in behind. One
## coming up steps out from behind that file at his own depth, till he can pass the men he goes up beside
## without shouldering them, and only then goes up. No source tells how the men went: it is the sim's own
## reading.


## How many men of each file of `unit` have none of `marks` (Unit._sim_soldier_fell_back): the men ahead of those who
## have.
static func ahead(unit: Unit, marks: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(unit._file_assignment_files)
	for i in range(unit._sim_soldier_fell_back.size()):
		if not unit._sim_soldier_fell_back[i] & marks:
			out[unit._sim_soldier_file[i]] += 1
	return out


## Whether files of `unit` are falling back or coming up, with men still on their way.
static func under_way(unit: Unit) -> bool:
	return not unit._sim_soldier_fell_back.is_empty() and unit._sim_soldier_fell_back.size() == unit._sim_soldier_pos.size() \
			and unit.couple_transit_active(unit._sim_soldier_fell_back.size())


## The places `slots` of the men of `unit` (its grid's own frame), with those who are still in the way
## of the middle files sent along their lanes. All as it is where no files fall back or come up.
static func places(unit: Unit, slots: PackedVector2Array) -> PackedVector2Array:
	var n: int = slots.size()
	if unit._sim_soldier_file.size() != n or not under_way(unit):
		return slots
	var men: PackedVector2Array = unit._slot_frame_positions(n)
	if men.is_empty():
		return slots
	var up: bool = unit._coming_up_from > 0
	var mark: int = 1 << (unit._fronts_before.size() - (0 if up else 1))   # of those on their way
	var files: int = unit._file_assignment_files if up else unit._fronts_before[-1]
	var on: int = unit._coming_up_from if up else unit._file_assignment_files
	var left: int = (files - on) / 2
	var front: PackedInt32Array = ahead(unit, mark)
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var body: float = 2.0 * unit.soldier_body_radius()
	# He may go up nearer than a file's space to the men he passes, by half of what is not their bodies.
	var clear: float = 0.5 * maxf(0.0, unit.file_pitch_wu() - body)
	var out := slots.duplicate()
	for i in range(n):
		if not unit._sim_soldier_fell_back[i] & mark:
			continue
		var f: int = unit._sim_soldier_file[i]
		if up:
			var inside: float = (men[i].x - slots[i].x) * (1.0 if f < left else -1.0)
			if inside > clear:
				var behind: int = f + left if f < left else f - (files - on) + left
				# half a rank more, so that he does not run onto the last man as the block halts
				out[i].y += (front[behind] + 0.5) * unit.rank_pitch_wu()
		elif men[i].y < slots[i].y - (ranks[i] - front[f] + 1) * unit.rank_pitch_wu() + body:
			out[i].x += (-left if f < left else files - on - left) * unit.file_pitch_wu()
	return out


## Give the men the files and ranks they go to, and lay the grid so that the men whose files stay
## stand on their places as they did: only the others have a walk. False, and the drill is over, where none
## of the men whose files stay is left.
static func take(unit: Unit, file_of: PackedInt32Array, rank_of: PackedInt32Array, files: int,
		marks: PackedByteArray, fronts: PackedInt32Array) -> bool:
	var mark: int = 1 << (maxi(fronts.size(), unit._fronts_before.size()) - 1)   # of those who walk
	var guide: int = range(marks.size()).find_custom(func(i: int) -> bool: return not marks[i] & mark)
	if guide < 0:
		FilesFallBack.forget(unit)
		return false
	var stood: Vector2 = unit.soldier_world_slots(unit.soldiers, false)[guide]
	var old_files: int = unit._file_assignment_files
	unit.install_file_assignment(file_of, rank_of, files, files)   # no reshape on the run: a drill
	unit._sim_soldier_fell_back = marks
	unit._fronts_before = fronts
	unit._coming_up_from = 0
	unit.position += stood - unit.soldier_world_slots(unit.soldiers, false)[guide]
	unit._arm_standoff_settle_window(unit._reshape_timeout(old_files))
	unit.send_to_new_places(unit._reshape_timeout(old_files))
	unit.note_front_depth()
	return true


## How far the centre of `unit`, with its files fallen back, lies from where it will once they have come up:
## short of it, as they come up beside the front rank, and aside where more fell back on one flank.
static func off_centre(unit: Unit) -> Vector2:
	if unit._fronts_before.is_empty() or unit._sim_soldier_fell_back.is_empty():
		return Vector2.ZERO
	var off: float = 0.0
	var fronts: PackedInt32Array = unit._fronts_before + PackedInt32Array([unit._file_assignment_files])
	for i in range(1, fronts.size()):
		off += FilesFallBack.aside(fronts[i - 1], fronts[i])
	var deeper: int = Array(unit.soldier_ranks(unit.soldiers)).max() + 1 - Array(ahead(unit, 0xff)).max()
	return Vector2(-off * unit.file_pitch_wu(), deeper * 0.5 * unit.rank_pitch_wu()).rotated(
			unit.soldier_block_world_angle())
