extends GutTest
## Source guard for the push-back crowd model (scripts/PushBack*.gd): it moves men's bodies and
## never reassigns their places. A place trade that wrote swapped cells back into the unit's slot
## table was committed once and caught only by review; Ezra's rule since is that
## a man in doubt follows his leader (PushBackFollow), with places never changing. So no push-back
## script writes a slot table, or a man's way to his place (Crowd.place), whether by assignment,
## compound assignment or a mutating call. The one place written is Crowd.add's, which builds the
## crowd from the units' own places (PushBackUnits.gather) and is exempt (BUILDS).
##
## A trade need not live in a push-back script: two once stood in scripts SoldierBodies.step ran, and
## this guard never read them. So the tables that say where each man stands (TABLE_WRITE) are read
## in every script, and may be written only where DEALS names the function and how many writes it
## holds: one more write there, or one anywhere else, fails. The agreed trade (AGREED) is the one
## change of place allowed after a deal.

const DIR := "res://scripts/"
## A write to a slot table or to a man's place: the name (`place`, or any name with `_slot` in it),
## any indexes, nested to any depth (`c.place[pairs[2 * q]]`; PCRE recursion, `(?&ix)`), an
## element's `.x` or `.y`, each may follow a space, then an assignment or compound assignment that is not a comparison, or a
## mutating call. A local declared `var place` is not the crowd's.
const WRITE := "(?<!var )(?<!\\w)(\\w*_slot\\w*|place)(\\s*(?<ix>\\[([^\\[\\]]|(?&ix))*\\]))*" \
		+ "(\\s*\\.[xy](?!\\w))?" \
		+ "\\s*(([-+*/%|&^]|<<|>>)?=(?!=)|\\.(set|append|append_array|push_back|push_front|insert" \
		+ "|fill|remove_at|resize|reverse|sort|clear|erase)\\()"
## The one line, file by file and function by function, that builds the crowd: Crowd.add appends
## each man's own place. Only that line is exempt, not the rest of its function.
const BUILDS := {"PushBackCrowd.gd": {"add": "place.append(p_place)"}}
## A write to one of the tables that hold every man's place: his file and rank, or his cell.
const TABLE_WRITE := "(?<!\\w)_sim_soldier_(file|rank|square_slot|row_slot)" \
		+ "(\\s*(?<ix>\\[([^\\[\\]]|(?&ix))*\\]))*" \
		+ "\\s*(([-+*/%|&^]|<<|>>)?=(?!=)|\\.(set|append|append_array|push_back|push_front|insert" \
		+ "|fill|remove_at|resize|reverse|sort|clear|erase)\\()"
## The functions that may write those tables, and the writes each holds.
const DEALS := {
	"DealUnderWay.gd": {"_hand_out": 2},   # the places an order deals, set right, at once or ticks later
	"ExelismosStep.gd": {"end": 1},   # faced about, the files are counted from the other end
	# The drill on the march numbers the files afresh, then deals the men of a file that is open.
	"IntervalsOpen.gd": {"deal": 2},
	"MarchingExplicatio.gd": {"begin": 1},
	"KeepersRally.gd": {"form_on": 2},   # the places a rally deals: its leader has the head of his file
	"SoldierMelee.gd": {"reap": 2},   # a casualty: the men behind him in his file close up
	"TierTransition.gd": {"demote": 3},   # a unit gives up its bodies, and its places with them
	"Unit.gd": {
		# An order deals the men their places, or a drill the files it makes.
		"_begin_explicatio": 2, "_begin_duplicatio": 2,
		"install_file_assignment": 2, "deal_slots_where_men_stand": 1,
		# A change of files deals them, and a loss or a gain closes the block up.
		"_ensure_file_assignment": 5, "_ensure_square_slot_assignment": 4,
		"_ensure_row_slot_assignment": 5, "close_up_row_slots": 3, "close_up_square_slots": 2,
		# A turn re-squares the block on its new front: the places are dealt, or named anew.
		"reform_ranks": 1, "_pair_after_quarter_fold": 1, "_bake_formation_mirror": 3,
		"_apply_row_slot_reflection": 1, "_apply_square_slot_reflection": 1,
		"hold_row_places": 1,   # each man's own cell is written down, and nobody moves
		"write_down_ranks": 1,   # so is each man's own rank
		"apply_snapshot_dict": 4,   # a saved battle is read back
	},
}
## The two scripts that change a man's place after the deal: men who block each other on the way to
## their places (NeighboursTrade), and riders on their way back from a chase, whom the 1916 drill has
## fall in without reference to their old places (RidersFallIn). The one line each may do it by: a table
## rewritten as itself with the entries of two men who picked each other exchanged
## (NeighboursTrade.agreed), by `pick`.
const AGREED_IN: Array[String] = ["NeighboursTrade.gd", "RidersFallIn.gd"]
const AGREED := "^\\s*unit\\.(_sim_soldier_\\w+) = (NeighboursTrade\\.)?agreed\\(unit\\.\\1, pick\\)\\s*$"
## Every statement that may name `pick` besides the agreed exchange: what each man picked for himself
## (picks, in either script), and the readings of it. Any other, such as a second name for it, a pick
## made another way or one handed on to be changed, fails the script's exchanges. The guard does not
## read inside picks; test_neighbours_trade.gd and test_riders_fall_in.gd hold that no man's pick there
## hangs on another's.
const PICK_USES: Array[String] = [
	"var pick: PackedInt32Array = picks(unit.to_slot_frame(unit._sim_soldier_pos), places, files, ranks, felt, may, on_place, standing)",
	"if agreed(files, pick) == files and agreed(ranks, pick) == ranks:",
	"if _is_agreed(pick, i):",
	"static func _is_agreed(pick: PackedInt32Array, i: int) -> bool:",
	"return pick[i] >= 0 and pick[pick[i]] == i",
	"static func agreed(table: Variant, pick: PackedInt32Array) -> Variant:",
	"for i in range(pick.size()):",
	"out[i] = table[pick[i]]",
	"var pick: PackedInt32Array = picks(unit.to_slot_frame(unit._sim_soldier_pos), places, back, power)",
]


func _push_back_scripts() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(DIR):
		if f.begins_with("PushBack") and f.ends_with(".gd"):
			out.append(DIR + f)
	return out


func _re() -> RegEx:
	var re := RegEx.new()
	assert_eq(re.compile(WRITE), OK, "the guard's pattern compiles")
	return re


## The lines of `text` (the script `file`) that write a slot table or a place, outside comments and
## other than the one line that builds the crowd (BUILDS).
func _writes(file: String, text: String) -> PackedStringArray:
	var re := _re()
	var hits := PackedStringArray()
	var fn: String = ""
	var lines: PackedStringArray = text.split("\n")
	for k in range(lines.size()):
		var raw: String = lines[k]
		if raw.begins_with("func ") or raw.begins_with("static func "):
			fn = raw.get_slice("func ", 1).get_slice("(", 0)
		elif not raw.is_empty() and not raw.begins_with("\t") and not raw.begins_with(" "):
			fn = ""
		var line: String = raw.strip_edges()
		if line.begins_with("#") or line.begins_with("##"):
			continue
		var code: String = line.get_slice("#", 0)
		if re.search(code) == null:
			continue
		if (BUILDS.get(file, {}) as Dictionary).get(fn, "") == code.strip_edges():
			continue
		hits.append("%s:%d %s" % [file, k + 1, line])
	return hits


func test_the_guard_sees_the_push_back_scripts() -> void:
	# Negative control: an empty scan would pass every check below.
	assert_gt(_push_back_scripts().size(), 5, "the PushBack scripts are found")


func test_no_push_back_script_writes_a_slot_table_or_a_place() -> void:
	var hits := PackedStringArray()
	for path in _push_back_scripts():
		hits.append_array(_writes(path.get_file(), FileAccess.get_file_as_string(path)))
	assert_eq(hits.size(), 0, "no push-back step reassigns a man's place: %s" % ", ".join(hits))


func test_the_guard_sees_the_crowd_build_its_places() -> void:
	# Negative control for the exemption: Crowd.add writes `place`, and only the exemption passes it.
	var text: String = FileAccess.get_file_as_string(DIR + "PushBackCrowd.gd")
	assert_true(text.contains("place.append("), "precondition: Crowd.add appends each man's place")
	var re := _re()
	assert_not_null(re.search("place.append(p_place)"), "the pattern sees the build's write")
	assert_eq(_writes("PushBackCrowd.gd", text).size(), 0, "and the build is exempt")
	assert_eq(_writes("PushBackOther.gd", "func add() -> void:\n\tplace.append(p_place)\n").size(), 1,
			"in no other script")
	assert_eq(_writes("PushBackCrowd.gd", "func other() -> void:\n\tplace.append(p_place)\n").size(),
			1, "nor in any other function of the crowd's")
	assert_eq(_writes("PushBackCrowd.gd",
			"func add() -> void:\n\tplace.append(p_place)\n\tplace[place.size() - 2] = p_place\n").size(),
			1, "nor any other write in the build")


func test_the_write_pattern_catches_a_trade() -> void:
	# Positive controls: each way of writing a slot table or a place must match.
	var re := _re()
	for line in ["bodies[g]._sim_soldier_square_slot = cells", "u._sim_soldier_square_slot[i] = cell",
			"c.place[i] = Vector2.ZERO", "c.place[m]=to", "c.place = places",
			"c.place[i] += shift", "c.place[i] -= shift", "u._sim_soldier_row_slot[i] += 1",
			"c.place.set(i, to)", "u._sim_soldier_square_slot.set(i, cell)", "c.place.fill(Vector2.ZERO)",
			"u._sim_soldier_square_slot.reverse()", "c.place[pairs[2 * q]] = to",
			"c.place[pairs[2 * q]] = c.place[pairs[2 * q + 1]]", "u._sim_soldier_square_slot[order[k]] = cell",
			"c.place[i].x = 3", "c.place[i].y -= 1", "c.place[a[b[k]]] = to", "c.place [i] = to",
			"c.place[i] .x = 3"]:
		assert_not_null(re.search(line), "the guard's pattern matches a write: %s" % line)
	# Negative controls: reading one is no write.
	for line in ["if a._sim_soldier_square_slot == b:", "var q: Vector2 = c.start[m] + c.place[m]",
			"if c.place[m] != Vector2.ZERO", "var w: Vector2 = c.place[i] if c.place[i] != Vector2.ZERO else want[i]",
			"var places: Vector2 = (c.start[y] + c.place[y]) - (c.start[o] + c.place[o])",
			"var cell: int = u._sim_soldier_square_slot[i]", "var place := Vector2.ZERO",
			"var place = m.goals[0]", "c.place[i].length_squared()", "c.place[i] <= x",
			"if c.place[pairs[2 * q]].x == 0.0:", "var w: float = c.place[i].x",
			"if c.place[a[b[k]]] == to:"]:
		assert_null(re.search(line), "a read is not a write: %s" % line)


## The statements of `text`, each on one line and without its comments: a line goes on while one of
## its brackets is open, or after a backslash.
func _statements(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var going: String = ""
	for line in text.split("\n"):
		going += (" " if not going.is_empty() else "") + line.get_slice("#", 0).strip_edges()
		if going.ends_with("\\"):
			going = going.trim_suffix("\\").strip_edges()
		elif going.count("(") + going.count("[") <= going.count(")") + going.count("]"):
			out.append(going)
			going = ""
	return out


## Whether every statement of `text` that names `pick` is one of PICK_USES or an agreed exchange.
func _picks_stand(text: String) -> bool:
	var re := RegEx.new()
	assert_eq(re.compile("\\bpick\\b"), OK, "the pick pattern compiles")
	var agreed := RegEx.new()
	assert_eq(agreed.compile(AGREED), OK, "the agreed pattern compiles")
	for said in _statements(text):
		if re.search(said) != null and not said in PICK_USES and agreed.search(said) == null:
			return false
	return true


## The functions of `text` (the script `file`) that write a place table more often than DEALS lets
## them, each with its writes. An agreed trade's (AGREED) are not counted.
func _undealt(file: String, text: String) -> PackedStringArray:
	var re := RegEx.new()
	assert_eq(re.compile(TABLE_WRITE), OK, "the table pattern compiles")
	var agreed := RegEx.new()
	assert_eq(agreed.compile(AGREED), OK, "the agreed pattern compiles")
	var may_agree: bool = file in AGREED_IN and _picks_stand(text)
	var writes := {}
	var fn: String = ""
	var lines: PackedStringArray = text.split("\n")
	for k in range(lines.size()):
		if lines[k].begins_with("func ") or lines[k].begins_with("static func "):
			fn = lines[k].get_slice("func ", 1).get_slice("(", 0)
		var code: String = lines[k].get_slice("#", 0)
		if re.search(code) != null and not code.begins_with("var ") \
				and not (may_agree and agreed.search(code) != null):
			writes[fn] = writes.get(fn, []) + [k + 1]
	var hits := PackedStringArray()
	for f in writes:
		if writes[f].size() > (DEALS.get(file, {}) as Dictionary).get(f, 0):
			hits.append("%s %s, lines %s" % [file, f, writes[f]])
	return hits


func test_no_script_moves_a_man_to_another_place_after_the_deal() -> void:
	var hits := PackedStringArray()
	var read: int = 0
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".gd"):
			hits.append_array(_undealt(f, FileAccess.get_file_as_string(DIR + f)))
			read += 1
	assert_gt(read, 100, "the scripts are found")
	assert_eq(hits.size(), 0, "a man's place is written outside the deals: %s" % "; ".join(hits))


## Controls: the trade that once ran in the bodies' step is seen, so is one more write in a function
## that deals, and a read is neither.
func test_the_table_guard_sees_a_trade() -> void:
	var trade := "static func step(unit: Unit) -> void:\n\tunit._sim_soldier_file = files\n" \
			+ "\tunit._sim_soldier_rank[i] = r\n\tunit._sim_soldier_row_slot.set(i, c)\n"
	assert_eq(_undealt("SomeTrade.gd", trade).size(), 1, "a trade in a script of its own")
	assert_eq(_undealt("NeighboursTrade.gd", trade).size(), 1, "or in the agreed trade's own, if one man settles it")
	var both := "static func step(unit: Unit) -> void:\n" \
			+ "\tunit._sim_soldier_file = agreed(unit._sim_soldier_file, pick)\n"
	assert_eq(_undealt("NeighboursTrade.gd", both).size(), 0, "two men who picked each other may change")
	assert_eq(_undealt("SomeTrade.gd", both).size(), 1, "in no other script")
	var riders: String = "static func step(unit: Unit) -> void:\n\t" + PICK_USES[-1] \
			+ "\n\tunit._sim_soldier_row_slot = NeighboursTrade.agreed(unit._sim_soldier_row_slot, pick)\n"
	assert_eq(_undealt("RidersFallIn.gd", riders).size(), 0, "but the riders back from a chase")
	assert_eq(_undealt("RidersFallIn.gd", riders.replace("power)", "power)\n\tpick[i] = j")).size(), 1,
			"who pick each for himself too")
	var chosen: String = PICK_USES[0]
	var picked := "static func step(unit: Unit) -> void:\n\t" + chosen.replace("felt,", "\n\t\t\tfelt,") \
			+ "\n\tunit._sim_soldier_rank = agreed(unit._sim_soldier_rank, pick)\n"
	assert_eq(_undealt("NeighboursTrade.gd", picked).size(), 0, "by what each picked for himself")
	for joint in [both.replace(", pick)", ", settle(unit))"), both.replace(", pick)", ", pick) if b else r"),
			both.replace("agreed(unit._sim_soldier_file", "agreed(unit._sim_soldier_rank"),
			picked.replace("picks(", "settle("), picked.replace("standing)", "standing) if calm else settle(unit)"),
			picked.replace("standing)\n", "standing) \\\n\t\t\tif calm else settle(unit)\n"),
			picked.replace("standing)", "standing)\n\tpick[i] = j"), picked.replace("standing)", "standing)\n\tpick.set(i, j)"),
			picked.replace("standing)", "standing)\n\tsettle(pick)"), picked.replace("standing)", "standing); settle(pick)"),
			picked.replace("standing)", "standing)\n\tvar q := pick\n\tq[0] = 1")]:
		assert_eq(_undealt("NeighboursTrade.gd", joint).size(), 1, "and by nothing else: %s" % joint)
	var reap := "func reap() -> void:\n" + "\tunit._sim_soldier_rank = closed\n".repeat(2)
	assert_eq(_undealt("SoldierMelee.gd", reap).size(), 0, "the casualty close-up may write")
	assert_eq(_undealt("SoldierMelee.gd", reap + "\tunit._sim_soldier_file[i] = f\n").size(), 1,
			"but no more than it does")
	var reads := "func f() -> void:\n\tled[_sim_soldier_file[i]] = i\n" \
			+ "\tif unit._sim_soldier_rank[i] == 0:\n\tvar r: int = _sim_soldier_rank[i]\n"
	assert_eq(_undealt("Unit.gd", reads).size(), 0, "a read is no write")
