class_name IntervalsOpen
extends RefCounted
## The intervals between the files of a block that doubles its files on the march (MarchingExplicatio):
## whether they are open yet, and who steps into them once they are. Each man goes by what he can see:
## how far off the man stands who leads the next file.

## An interval is open once this share of it is there, and a man has closed up once he is no farther
## behind the man ahead than his distance and the share still wanting here.
const OPENED: float = 0.9


## The front man of each file of `unit`, NONE where nobody leads one.
static func front_men(unit: Unit) -> PackedInt32Array:
	unit.write_down_ranks()
	var front := PackedInt32Array()
	front.resize(unit._file_assignment_files)
	front.fill(SoldierKeepingPlan.NONE)
	for i in range(unit.soldiers):
		if unit._sim_soldier_rank[i] == 0:
			front[unit._sim_soldier_file[i]] = i
	return front


## Whether the man who leads file `f` has the ground of every file between him and the next man who
## leads one on his `side` (1 the right, -1 the left), or nobody beyond him there.
static func has_room(unit: Unit, front: PackedInt32Array, f: int, side: int) -> bool:
	if side == 0:
		return true   # the guide, who opens out from nobody
	var next: int = f + side
	while next >= 0 and next < front.size() and front[next] < 0:
		next += side
	if next < 0 or next >= front.size() or front[f] < 0:
		return true
	return unit._sim_soldier_pos[front[f]].distance_to(unit._sim_soldier_pos[front[next]]) \
			>= OPENED * absi(next - f) * unit.file_pitch_wu()


## The number the men who stay in old file `k` have among twice as many files.
static func stays(unit: Unit, k: int) -> int:
	return 2 * k + (0 if UnitFormation.explicatio_opens_right(k, unit._explicatio_lane_split,
			unit._explicatio_inward) else 1)


## Send the men of each old file in `shut` whose interval has opened into it. All of them go at once when
## the block no longer goes by its own keeping, and nobody when its files were dealt again meanwhile.
static func step_in(unit: Unit, shut: Array) -> void:
	if unit._sim_soldier_role.size() != unit.soldiers \
			or UnitFormation.frontage(unit) != unit._file_assignment_files:
		unit._widens_when_square = {}
		return
	var ready: Array = shut
	if unit.keeps_relationally(unit.soldiers):
		var front: PackedInt32Array = front_men(unit)
		ready = shut.filter(func(k: int) -> bool:
			var f: int = stays(unit, k)
			return has_room(unit, front, f, 1 if f % 2 == 0 else -1) \
					and has_room(unit, front, f, signi(unit.keep_guide_file - f)))
		if unit._widens_when_square["opening"] == ExplicatioOpening.Reading.FILES_FIRST \
				and ready.size() < shut.size():
			return   # the files open first, all of them
	if ready.is_empty():
		return
	# A file that opens to the guide's right has his role only once its leader is up beside him.
	var guide: int = SoldierKeepingGuide.guide_of(unit)
	deal(unit, ready)
	if guide >= 0:
		unit.keep_guide_file = unit._sim_soldier_file[guide]
		unit.guide_awaits_right = true
	unit.note_file_assignment_changed(DealUnderWay.Then.OVER)
	var left: Array = shut.filter(func(k: int) -> bool: return not ready.has(k))
	unit._widens_when_square["shut"] = left
	if left.is_empty():   # the next doubling ordered, if there is one, waits its turn from here
		unit._widens_when_square = unit._widens_when_square.get("next", {})


## Send in the men of `unit` who still wait, before it is given another front.
static func all_step_in(unit: Unit) -> void:
	if unit._widens_when_square.has("shut") and unit._sim_soldier_role.size() == unit.soldiers \
			and UnitFormation.frontage(unit) == unit._file_assignment_files:
		deal(unit, unit._widens_when_square["shut"])


## Deal the men of the old files in `ready` between their file and the interval beside it.
static func deal(unit: Unit, ready: Array) -> void:
	unit.write_down_ranks()
	var men: Array = range(unit.soldiers).filter(func(i: int) -> bool:
		return ready.has(unit._sim_soldier_file[i] / 2))
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	for i: int in men:
		files.append(unit._sim_soldier_file[i] / 2)
		ranks.append(unit._sim_soldier_rank[i])
	var dealt: Dictionary = UnitFormation.explicatio_assignment(files, ranks,
			unit._file_assignment_files / 2, unit._explicatio_lane_split,
			int(unit._widens_when_square["drill"]), unit._explicatio_inward)
	for m in range(men.size()):
		unit._sim_soldier_file[men[m]] = dealt["files"][m]
		unit._sim_soldier_rank[men[m]] = dealt["ranks"][m]
		unit._sim_soldier_role[men[m]] = dealt["roles"][m]
