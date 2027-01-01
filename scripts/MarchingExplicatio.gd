class_name MarchingExplicatio
extends RefCounted
## The explicatio done on the march (Unit.set_frontage), as Xenophon's brigadier brings his men from
## double file to fours without a halt (Cyropaedia 2.3.21). The files are dealt as in the standing
## drill, half-file or alternate ranks, and from then on every man goes by the men he keeps on, as he
## does on any march: the file leaders open out from their guide, who marches on, and the men dealt to
## an interval walk up it until each stands beside the man he is now level with.
## - The guide is still the man who led, and his file is the one the others open out from, whichever
##   flank the order holds. The held flank settles which side of its file each interval is on.
## - A block closer than open order, or still forming up, doubles its files once it is open and closed up.
## - The files double onto new ground only. Onto the same ground, or by a block whose men keep no files,
##   the widen on the march is the lateral deal.

## Whether `unit`, on `old_files`, can double its files as it marches.
static func can(unit: Unit, old_files: int, new_files: int, ground: int) -> bool:
	return new_files == old_files * 2 and ground == UnitFormation.ExplicatioGround.LENGTHEN \
			and unit.marches_on_guide() and unit.keeps_relationally(unit.soldiers) \
			and unit._file_assignment_files == old_files and SoldierKeepingGuide.guide_of(unit) >= 0


## Whether `unit` can begin to double its files now: it is formed in open order, and no man of an
## earlier doubling still waits to step out.
static func is_ready(unit: Unit) -> bool:
	return not Unit.in_close_order(unit.formation_mode) \
			and not unit._widens_when_square.has("shut") and formed(unit)


## Whether `unit` stands ready to double its files: every man of the front has his interval from the man
## of the next file and is level with him, and nobody is still on his way up to the man ahead of him.
static func formed(unit: Unit) -> bool:
	unit.write_down_ranks()
	var at: Dictionary = {}
	for i in range(unit.soldiers):
		at[Vector2i(unit._sim_soldier_file[i], unit._sim_soldier_rank[i])] = unit._sim_soldier_pos[i]
	var files: float = unit.file_pitch_wu()
	for place: Vector2i in at:
		var ahead: Vector2 = at.get(place - Vector2i(0, 1), at[place])
		if ahead.distance_to(at[place]) > (2.0 - IntervalsOpen.OPENED) * unit.rank_pitch_wu():
			return false
		var beside := place + Vector2i(1, 0)
		if place.y == 0 and at.has(beside) and absf(at[beside].distance_to(at[place]) - files) \
				> (1.0 - IntervalsOpen.OPENED) * files:
			return false
	return true


## Have `unit` do `then`, a change of width as Unit._after_opening reads it, once it is ready (is_ready).
static func form_first(unit: Unit, then: Dictionary) -> void:
	then["marching"] = true
	if unit._widens_when_square.has("shut"):
		unit._widens_when_square["next"] = then
		return
	unit.set_formation(Unit.FORMATION_LOOSE)
	unit._widens_when_square = then


## Go on for a tick with what waits on `unit`: the widen, until the block has opened out, or the men who
## step into the intervals, until theirs are open. The widen lapses when the block fights, turns to
## another formation or has another width by then; one that has come to a halt does it as a standing drill.
static func step(unit: Unit) -> void:
	var then: Dictionary = unit._widens_when_square
	if then.has("shut"):
		IntervalsOpen.step_in(unit, then["shut"])
		return
	var files: int = UnitFormation.frontage(unit)
	if unit.formation_mode != Unit.FORMATION_LOOSE or files != int(then["from"]) or unit.is_engaged() \
			or unit.state != Unit.State.MOVING and not SquaresFirst.holds(unit):
		unit._widens_when_square = {}
	elif unit.has_move_target and not (can(unit, files, files * 2, int(then["ground"])) and formed(unit)):
		return
	else:
		unit._widens_when_square = {}
		unit._after_opening(then)


## Number the files of `unit` for twice as many, and open them. The men `drill` sends into the interval
## beside a file step into it once it is there (ExplicatioOpening.Reading.TOGETHER), or once the whole front
## has opened (FILES_FIRST): there is no ground for them until then (IntervalsOpen.step_in).
static func begin(unit: Unit, old_files: int, split: int, drill: int, inward: bool, opening: int) -> void:
	unit.write_down_ranks()
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	unit._explicatio_lane_split = split
	unit._explicatio_inward = inward
	unit._file_assignment_files = old_files * 2
	unit._sim_soldier_role = PackedByteArray()
	unit._sim_soldier_role.resize(unit.soldiers)
	for i in range(unit.soldiers):
		unit._sim_soldier_file[i] = IntervalsOpen.stays(unit, unit._sim_soldier_file[i])
	unit._widens_when_square = {"marching": true, "shut": range(old_files), "drill": drill,
			"opening": opening}
	unit.keep_guide_file = unit._sim_soldier_file[guide]
	unit.note_file_assignment_changed(DealUnderWay.Then.OVER)
