class_name NextToHim
## The comrades a man of a standing block can ask to change places. Men with nothing else to do need not
## be pressed together for it: one the last fight left among the ranks, stopped a hand's breadth short
## of every comrade, asks those of the files and ranks beside him. No source we hold says how men sorted
## themselves out after a fight: it is the sim's reading.


## An index list to a man, as Unit._sim_felt has it: for each man of `here` farther than `on_place` from
## his place the comrades within `reach` of him, and for each of those comrades that man. Empty when
## everyone is on his place.
static func of(here: PackedVector2Array, places: PackedVector2Array, on_place: float, reach: float) -> Array:
	var off := OffTheirPlaces.new(here, places, on_place, reach)
	var out: Array = []
	if off.men.is_empty():
		return out
	for i in range(here.size()):
		out.append(PackedInt32Array())
	for i in range(here.size()):
		for k in off.about(here[i], reach):
			if k == i:
				continue
			out[i].append(k)
			if off.is_off[i] == 0:
				out[k].append(i)
	return out


## How far the next man stands in `unit`, he of the next file and rank included.
static func reach_in(unit: Unit) -> float:
	return Vector2(unit.file_pitch_wu(), unit.rank_pitch_wu()).length() + unit.soldier_body_radius()
