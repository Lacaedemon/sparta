class_name NeighboursTrade
## Two men on their way to their places who block each other change places when both choose to.
## Bodies do not pass through each other, so a man who comes in after his neighbours can find them
## standing between him and his place, as stuck as he is. Each man picks for himself, from where he,
## the comrades about him and their places stood last tick, the one he would change with, and nobody
## decides for another: only two men who picked each other change.
## It is the one change of place after the deal. Each man answers for himself whether he may change:
## not while a foe stands in his reach (he is fighting), nor while he follows his leader in a drill,
## where he may have to pass a comrade on purpose (the countermarch, the duplicatio). A block never
## re-formed makes none, on the march as well: its ranks are not dealt, so it keeps the places it was
## drawn up in and its men follow the men they began behind. Nor does any while men wait for the
## places of a deal (DealUnderWay). No source we hold says what men do here: it is the sim's reading.


## Let the men of `unit` who are on their way change places. A man changes only with a comrade he is
## up against: their bodies touch, or would within a step. The places are laid out afresh from what a
## snapshot of the unit carries. What goes with the place changes hands too: the lead of a column an
## explicatio dealt (Unit._sim_soldier_role). And each of the two is on his way again, the one who stood
## in his place already included, for the reading of where the block stands (Unit._couple_transit).
static func step(unit: Unit, delta: float) -> void:
	var n: int = unit.soldiers
	if unit._sim_soldier_pos.size() != n:
		return
	var by_file: bool = unit._effective_file_major_reform() and not unit.in_square()
	var may: PackedByteArray = OnHisWay.of(unit, by_file, delta).duplicate()
	if may.size() != n:
		return
	for i in range(n):
		if _held(unit, i):
			may[i] = 0
	if may.count(1) < 2:
		return
	var places: PackedVector2Array = unit.formation_slots(n, true, false)   # deals new ones first
	var files: PackedInt32Array = unit._sim_soldier_file
	var ranks: PackedInt32Array = unit._sim_soldier_rank
	if not by_file:
		var wide: int = unit.formation_files(n)
		files = PackedInt32Array()
		ranks = PackedInt32Array()
		for cell in (unit._sim_soldier_square_slot if unit.in_square() else unit._sim_soldier_row_slot):
			files.append(cell % wide)
			ranks.append(cell / wide)
	if places.size() != n or files.size() != n or ranks.size() != n or DealUnderWay.waited_for(unit):
		return
	var near: float = 2.0 * unit.soldier_body_radius() + unit.jog_speed * delta
	var pick: PackedInt32Array = picks(unit.to_slot_frame(unit._sim_soldier_pos), places, files, ranks,
			near, may)
	if agreed(files, pick) == files and agreed(ranks, pick) == ranks:
		return
	if by_file:
		unit._sim_soldier_file = agreed(unit._sim_soldier_file, pick)
		unit._sim_soldier_rank = agreed(unit._sim_soldier_rank, pick)
		if unit._sim_soldier_role.size() == n:
			unit._sim_soldier_role = agreed(unit._sim_soldier_role, pick)
		unit.note_file_assignment_changed()
	elif unit.in_square():
		unit._sim_soldier_square_slot = agreed(unit._sim_soldier_square_slot, pick)
	else:
		unit._sim_soldier_row_slot = agreed(unit._sim_soldier_row_slot, pick)
	if unit.couple_transit_active(n):
		for i in range(n):
			if _is_agreed(pick, i):
				unit._couple_transit[i] = 1


## Whether man `i` of `unit` is held to the place he has, by what he himself sees: a foe stood in his
## reach as the tick began (ManContact.mark, Unit._sim_in_reach), or he follows his leader in a drill
## and has yet to take his place in it (Unit._explicatio_following).
static func _held(unit: Unit, i: int) -> bool:
	var reach: PackedByteArray = unit._sim_in_reach
	var follows: PackedByteArray = unit._explicatio_following
	return (i < reach.size() and reach[i] != 0) or (i < follows.size() and follows[i] == 1)


## Whether man `i` and the man he picked picked each other.
static func _is_agreed(pick: PackedInt32Array, i: int) -> bool:
	return pick[i] >= 0 and pick[pick[i]] == i


## `table`, a packed array with an entry to a man, with the entries of every two men who picked each
## other exchanged.
static func agreed(table: Variant, pick: PackedInt32Array) -> Variant:
	var out: Variant = table.duplicate()
	for i in range(pick.size()):
		if _is_agreed(pick, i):
			out[i] = table[pick[i]]
	return out


## The comrade each man would change places with, or -1: of the men within `near` of him, the one with
## whom the change brings the two of them nearest their places, taken together (the squares of the
## distances add up to least against what they do now). Of two alike, the one whose place is nearer
## the front, and then the one nearer the block's left (`files`, `ranks`). Only men `may` allows pick
## and are picked. No man's pick reads another's.
static func picks(here: PackedVector2Array, places: PackedVector2Array, files: PackedInt32Array,
		ranks: PackedInt32Array, near: float, may: PackedByteArray) -> PackedInt32Array:
	var grid := PushBackGrid.new(here, near)
	var out := PackedInt32Array()
	out.resize(here.size())
	out.fill(-1)
	for i in range(here.size()):
		var most: float = 0.0
		for j in (grid.near(here[i], near) if may[i] == 1 else PackedInt32Array()):
			var apart: Vector2 = here[j] - here[i]
			var gain: float = (places[i] - places[j]).dot(apart)
			if j == i or may[j] == 0 or apart.length_squared() > near * near or gain <= 0.0 or gain < most:
				continue
			var k: int = out[i]
			if gain > most or ranks[j] < ranks[k] or (ranks[j] == ranks[k] and files[j] < files[k]):
				most = gain
				out[i] = j
	return out
