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


## Assert, in test `t`, that a full state dump of the battle (DemoState.build_snapshot) leaves
## every field of `u`'s drill and its whole snapshot (Unit.to_snapshot_dict) as they were, and
## dumps the slots a read of the plan gives (where each man is going), a plan there being to read.
## `when` names the moment for the messages. The read the slots are checked against keeps its
## plan, as a tick's would.
static func assert_a_dump_writes_nothing(t: GutTest, u: Unit, when: String) -> void:
	var drill: Dictionary = copy(u)
	var snap: Dictionary = u.to_snapshot_dict()
	var dump: Dictionary = DemoState.build_snapshot(u.get_tree(), 0, {}, 1.0, true)
	t.assert_eq(copy(u), drill, "%s: the dump left the drill as it was" % when)
	t.assert_eq(u.to_snapshot_dict(), snap, "%s: the dump left the unit as it was" % when)
	var dumped: Array = []
	for rec in dump["units"]:
		if rec["uid"] == u.uid:
			dumped = rec["soldiers_full"]["slots"]
	t.assert_true(u._refresh_explicatio_follow(u.soldiers), "%s: a plan to read" % when)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	t.assert_eq(dumped.size(), slots.size(), "%s: a slot for each man" % when)
	for i in range(mini(dumped.size(), slots.size())):
		t.assert_eq(dumped[i], DemoState.vec2_pair(slots[i]), "%s: man %d's place" % [when, i])
