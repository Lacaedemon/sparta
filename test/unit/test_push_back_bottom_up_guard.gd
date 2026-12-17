extends GutTest
## Source guard for the push-back crowd model (scripts/PushBack*.gd): it moves men's bodies and
## never reassigns their places. A place trade that wrote swapped cells back into the unit's slot
## table was committed once on #2078 and caught only by review (#2117); Ezra's rule since is that
## a man in doubt follows his leader (PushBackFollow), with places never changing. So no push-back
## script writes a slot table, or a man's way to his place (Crowd.place), whether by assignment,
## compound assignment or a mutating call. The one place written is Crowd.add's, which builds the
## crowd from the units' own places (PushBackUnits.gather) and is exempt (BUILDS).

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
