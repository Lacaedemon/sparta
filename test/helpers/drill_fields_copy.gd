extends RefCounted
## Shared by the tests that check a demo dump moves no drill on. Not a GUT test (no test_
## prefix), so the runner never collects it; preload it as a const.


## Every field of `u`'s explicatio or duplicatio drill (named _explicatio_* or _duplicatio_*),
## read off the script's own property list and deep-copied, so a write into an array in place
## shows as a change too.
static func copy(u: Unit) -> Dictionary:
	var out: Dictionary = {}
	for p in u.get_property_list():
		var field: String = p["name"]
		if not (field.begins_with("_explicatio_") or field.begins_with("_duplicatio_")):
			continue
		var v: Variant = u.get(field)
		if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY \
				or typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
			v = v.duplicate(true) if typeof(v) <= TYPE_ARRAY else v.duplicate()
		out[field] = v
	return out
