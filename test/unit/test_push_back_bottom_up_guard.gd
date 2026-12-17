extends GutTest
## Source guard for the push-back crowd model (scripts/PushBack*.gd): it moves men's bodies and
## never reassigns their places. A place trade that wrote swapped cells back into the unit's slot
## table was committed once on #2078 and caught only by review (#2117); Ezra's rule since is that
## a man in doubt follows his leader (PushBackFollow), with places never changing.

const DIR := "res://scripts/"


func _push_back_scripts() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(DIR):
		if f.begins_with("PushBack") and f.ends_with(".gd"):
			out.append(DIR + f)
	return out


func test_the_guard_sees_the_push_back_scripts() -> void:
	# Negative control: an empty scan would pass every check below.
	assert_gt(_push_back_scripts().size(), 5, "the PushBack scripts are found")


func test_no_push_back_script_writes_a_slot_table() -> void:
	var re := RegEx.new()
	re.compile("_slot\\w*(\\[[^\\]]*\\])?\\s*=[^=]")
	var hits := PackedStringArray()
	for path in _push_back_scripts():
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		for k in range(lines.size()):
			var line: String = lines[k].strip_edges()
			if line.begins_with("#"):
				continue
			if re.search(line) != null:
				hits.append("%s:%d %s" % [path, k + 1, line])
	assert_eq(hits.size(), 0, "no push-back step reassigns a man's place: %s" % ", ".join(hits))


func test_the_slot_write_pattern_catches_a_trade() -> void:
	# Positive control: the line the removed trade used must match.
	var re := RegEx.new()
	re.compile("_slot\\w*(\\[[^\\]]*\\])?\\s*=[^=]")
	assert_not_null(re.search("bodies[g]._sim_soldier_square_slot = cells"),
			"the guard's pattern matches a slot-table write")
	assert_null(re.search("if a._sim_soldier_square_slot == b:"), "a comparison is not a write")
