class_name NeighboursTrade
## Two men on their way to their places who block each other change places when both choose to.
## Bodies do not pass through each other, so a man who comes in after his neighbours can find them
## standing between him and his place, as stuck as he is. Each man picks for himself, from where he,
## the comrades about him and their places stood last tick, the one he would change with, and nobody
## decides for another: only two men who picked each other change. A man no such change helps may take
## the place of a comrade who steps up into an empty one (StepsUp).
## A block that keeps its files and stands with nothing to do or waits its turn at a ford
## (OnHisWay.stands_about) does the same for men the last fight left out of their ranks, and there a
## man who makes no headway may ask any comrade next to him (NextToHim).
## The men of a square do it as they close up, as it marches and as it stands. They end body to body on every
## side, so the last to come in have no way round anybody.
## It is the one change of place after the deal. A block at a drill or fighting makes none: there a man
## may have to pass a comrade on purpose (the countermarch, the duplicatio). The one exception is a
## countermarch ordered while men are still walking to places they waited for (DealUnderWay): they go on
## changing places. A block never re-formed makes none as it marches: its ranks are not dealt, so its men
## follow the men they began behind. A troop drawing off to charge again does: its riders come out of the
## fight mixed (OnHisWay.draws_off). No source we hold says what men do here: it is the sim's reading.


## Let the men of `unit` who are on their way change places. A man of a block on the move changes only
## with a comrade he is up against, and each must have felt the other against him on the last tick
## (Unit._sim_felt, PushBackFelt): each stopped short of the other, or their bodies touched. The places are laid out
## afresh from what a snapshot of the unit carries. What goes with the place changes hands too: the
## lead of a column an explicatio dealt (Unit._sim_soldier_role). And each of the two is on his way
## again, the one who stood in his place already included, for the reading of where the block stands
## (Unit._couple_transit).
static func step(unit: Unit, _delta: float) -> void:
	var n: int = unit.soldiers
	if unit.state == Unit.State.FIGHTING or unit.is_engaged() or unit.explicatio_drill_active() \
			or unit._sim_soldier_pos.size() != n:
		return
	var by_file: bool = unit._effective_file_major_reform() and not unit.in_square()
	var may: PackedByteArray = OnHisWay.of(unit, by_file)
	if may.size() != n or may.count(1) < 2:
		return
	var places: PackedVector2Array = unit.formation_slots(n, true, false)   # deals new ones first
	var felt: Array = unit._sim_felt
	var on_place: float = unit.soldier_body_radius() if OnHisWay.straight_in(unit) else 0.0
	var standing: bool = OnHisWay.stands_about(unit)
	if standing and places.size() == n:
		on_place = unit.soldier_body_radius()
		felt = NextToHim.of(unit.to_slot_frame(unit._sim_soldier_pos), places, unit._sim_body_vel, on_place,
				NextToHim.reach_in(unit), NextToHim.NO_HEADWAY * unit.walk_speed)
		if felt.is_empty():
			return   # everyone is in his place, or on a clear way to it
	if not by_file and not unit.in_square():
		unit.hold_row_places()   # a troop that draws off, kept by its rows
	var cells: Array = NeighboursCells.of(unit, n, by_file)
	var files: PackedInt32Array = cells[0]
	var ranks: PackedInt32Array = cells[1]
	if places.size() != n or files.size() != n or ranks.size() != n or felt.size() != n \
			or DealUnderWay.waited_for(unit):
		return
	var pick: PackedInt32Array = picks(unit.to_slot_frame(unit._sim_soldier_pos), places, files, ranks,
			felt, may, on_place, standing)
	if agreed(files, pick) == files and agreed(ranks, pick) == ranks:
		return
	if by_file:
		unit.write_down_ranks()
		unit._sim_soldier_file = agreed(unit._sim_soldier_file, pick)
		unit._sim_soldier_rank = agreed(unit._sim_soldier_rank, pick)
	elif unit.in_square():
		unit._sim_soldier_square_slot = agreed(unit._sim_soldier_square_slot, pick)
	else:
		unit._sim_soldier_row_slot = agreed(unit._sim_soldier_row_slot, pick)
	if unit._sim_soldier_role.size() == n:
		unit._sim_soldier_role = agreed(unit._sim_soldier_role, pick)
	if unit._sim_soldier_fell_back.size() == n:
		unit._sim_soldier_fell_back = agreed(unit._sim_soldier_fell_back, pick)
	unit.note_file_assignment_changed()
	var transit: bool = unit.couple_transit_active(n)
	for i in range(n):
		if _is_agreed(pick, i):
			if transit:
				unit._couple_transit[i] = 1
			if unit._off_his_place.size() == n:
				unit._off_his_place[i] = 1   # and on his way back to his file after a fight (FormsAgain)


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


## The comrade each man would change places with, or -1: of the comrades he felt against him last
## tick (`felt`, Unit._sim_felt: an index list to a man), the one with whom the change brings the two
## of them nearest their places, taken together (the squares of the distances add up to least
## against what they do now). Of two alike, the one whose place is nearer the front, and then the one
## nearer the block's left (`files`, `ranks`). A man with none picks as StepsUp.choice has it, if he is
## not within `on_place` of his place (0: nobody does). In a block that stands (`standing`) none makes a
## change that leaves the longer of the two walks as long or longer: men who feel each other all the
## while would change to step up, and the next tick change back. Only men `may` allows pick and are
## picked. No man's pick reads another's, so two who picked each other each felt the other.
static func picks(here: PackedVector2Array, places: PackedVector2Array, files: PackedInt32Array,
		ranks: PackedInt32Array, felt: Array, may: PackedByteArray,
		on_place: float = 0.0, standing: bool = false) -> PackedInt32Array:
	var off := OffTheirPlaces.new(here, places, on_place, maxf(2.0 * on_place, 1.0))
	var out := PackedInt32Array()
	out.resize(here.size())
	out.fill(-1)
	for i in range(here.size()):
		var most: float = 0.0
		for j in (felt[i] if may[i] == 1 else PackedInt32Array()):
			var apart: Vector2 = here[j] - here[i]
			var gain: float = (places[i] - places[j]).dot(apart)
			if j == i or may[j] == 0 or gain <= 0.0 or gain < most \
					or (standing and not eases_the_longer_walk(here[i], here[j], places[i], places[j])):
				continue
			var k: int = out[i]
			if gain > most or ranks[j] < ranks[k] or (ranks[j] == ranks[k] and files[j] < files[k]):
				most = gain
				out[i] = j
		if out[i] < 0 and may[i] == 1 and not off.men.is_empty():
			var k: int = StepsUp.choice(i, here, places, felt[i], may, off)
			if k >= 0 and (not standing or eases_the_longer_walk(here[i], here[k], places[i], places[k])):
				out[i] = k
	return out


## Whether, of a man at `at` with his place at `place` and one at `at_b` with his at `place_b`, the one
## who then has the longer way to go has less far than either has now, if they change places.
static func eases_the_longer_walk(at: Vector2, at_b: Vector2, place: Vector2, place_b: Vector2) -> bool:
	return maxf(at.distance_squared_to(place_b), at_b.distance_squared_to(place)) \
			< maxf(at.distance_squared_to(place), at_b.distance_squared_to(place_b))
