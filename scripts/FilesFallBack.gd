class_name FilesFallBack
extends RefCounted
## A drilled block passes a gap narrower than its front as Xenophon's Greeks passed theirs (Anabasis 3.4.19
## to 3.4.23): where the wings had to close in, the companies told off for it fell back behind, and
## came up into the space again when the wings drew apart. Here the outer files of a block fall back
## behind its middle ones, the block goes through, and they come up on the flanks once there is room.
## Each file goes whole behind one of the middle files, and so back again.
## Xenophon tells of whole companies, not of the files of one block, so the drill inside a block is the
## sim's own reading, and so is it that half the files fall back at a time, a quarter from either flank,
## after the drills that double and halve a front.


## The files of the middle, that go on, of a front of `files`: the rest fall back.
static func middle(files: int) -> int:
	return (files + 1) / 2


## Whether `unit` can do it: drilled foot in line that keeps its files, square to the way it faces, not
## fighting and at no other drill.
static func can(unit: Unit) -> bool:
	return unit._effective_file_major_reform() and not unit.in_square() and not unit.is_engaged() \
			and not unit.can_keep_relationally() and not unit.explicatio_drill_active() \
			and unit.ordered_facing == Vector2.ZERO and unit.march_front == Vector2.ZERO \
			and unit.frontage_anchor_offset == 0.0 and not unit._formation_mirror_x \
			and unit.tier != FormationTier.FAR and unit._sim_soldier_pos.size() == unit.soldiers \
			and cos(unit.grid_fold()) > cos(PI * 0.25)


## The outer files of `unit` fall back behind the middle ones, which keep their ground.
static func fall_back(unit: Unit) -> void:
	var files: int = unit.formation_files(unit.soldiers)
	unit._ensure_file_assignment(unit.soldiers, files)
	var on: int = middle(files)
	var left: int = (files - on) / 2
	var file_of := unit._sim_soldier_file.duplicate()
	var rank_of: PackedInt32Array = unit.soldier_ranks(unit.soldiers)
	var depth := PackedInt32Array()
	depth.resize(files)
	for f in file_of:
		depth[f] += 1
	if unit._fronts_before.is_empty():
		unit._override_before = unit.frontage_override
		unit._fell_back = PackedByteArray()
		unit._fell_back.resize(unit.soldiers)
	var marks := unit._fell_back.duplicate()
	for i in range(file_of.size()):
		var f: int = file_of[i]
		var stays: bool = f >= left and f < left + on
		file_of[i] = f - left if stays else (f if f < left else f - (files - on))
		if not stays:
			rank_of[i] += depth[file_of[i] + left]
			marks[i] = unit._fronts_before.size() + 1
	var fronts := unit._fronts_before.duplicate()
	fronts.append(files)
	_take_places(unit, file_of, rank_of, on, marks, fronts)


## The files that fell back last come up again on the flanks of `unit`, whose middle files keep their
## ground.
static func come_up(unit: Unit) -> void:
	var fronts := unit._fronts_before.duplicate()
	var files: int = fronts[-1]
	var on: int = unit._file_assignment_files
	var left: int = (files - on) / 2
	var file_of := unit._sim_soldier_file.duplicate()
	var rank_of: PackedInt32Array = unit.soldier_ranks(unit.soldiers)
	var ahead: PackedInt32Array = FallBackLanes.ahead(unit, fronts.size())
	for i in range(file_of.size()):
		var f: int = file_of[i]
		if unit._fell_back[i] < fronts.size():
			file_of[i] = f + left
			continue
		rank_of[i] -= ahead[f]
		file_of[i] = f if f < left else f + files - on
	fronts.resize(fronts.size() - 1)
	_take_places(unit, file_of, rank_of, files, unit._fell_back, fronts)
	unit._coming_up_from = on
	if not unit.has_move_target:
		unit.march_ended_at = unit.position   # the same march's end, read off the wider front
	if fronts.is_empty():
		unit.frontage_override = unit._override_before


## Another order for its front, or another deal of its files, overtakes it: they stay as they are dealt.
static func forget(unit: Unit) -> void:
	if not unit._fronts_before.is_empty():
		unit.frontage_override = unit._override_before
	unit._fronts_before = PackedInt32Array()
	unit._fell_back = PackedByteArray()
	unit._coming_up_from = 0


## Give the men the files and ranks they go to, and lay the grid so that the men whose files stay
## stand on their places as they did: only the others have a walk.
static func _take_places(unit: Unit, file_of: PackedInt32Array, rank_of: PackedInt32Array, files: int,
		marks: PackedByteArray, fronts: PackedInt32Array) -> void:
	var level: int = maxi(fronts.size(), unit._fronts_before.size())
	var guide: int = range(marks.size()).filter(func(i: int) -> bool: return marks[i] < level)[0]
	var stood: Vector2 = unit.soldier_world_slots(unit.soldiers, false)[guide]
	var old_files: int = unit._file_assignment_files
	unit.install_file_assignment(file_of, rank_of, files, files)   # no reshape on the run: a drill
	unit._fell_back = marks
	unit._fronts_before = fronts
	unit._coming_up_from = 0
	unit.position += stood - unit.soldier_world_slots(unit.soldiers, false)[guide]
	unit._arm_standoff_settle_window(unit._reshape_timeout(old_files))
	unit.send_to_new_places(unit._reshape_timeout(old_files))
	unit.note_front_depth()
