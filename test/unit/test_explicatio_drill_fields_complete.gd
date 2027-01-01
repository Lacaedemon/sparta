extends GutTest
## A demo dump takes a unit's variables before it reads and puts them back after (DemoPutBack).
## This holds it to what a read of a drill's plan really writes: after the read and the put-back,
## every script variable of the unit, deep-copied, is as it was, so a read that writes into an array
## in place, or into one the dump does not take, fails here rather than leaving a dump with a drill
## moved on. test_demo_put_back.gd holds it to the same for the men's places in the block.
##
## The read is made on a new unit restored from the drilling unit's snapshot, as a replay
## restores one, so every variable the snapshot does not carry starts where a new unit's _ready
## leaves it and a cache the live ticks had already settled shows as a change. What stays unseen:
## an object held in a
## variable and changed in place (objects are compared by reference), and any state that is not
## a script variable of the unit itself (a static, another object's field).
## The read paths staged: the explicatio with its files first and men waiting, its guide taken up
## when the guide's file has fallen, and the duplicatio (the explicatio in reverse) in both of its
## readings, walking and facing about, and with its guide's file fallen.

const SPAWN := Vector2(500, 300)

var _battle: Node = null
var _holder: Node = null   # parent of the restored units, and of the effects a man's fall adds


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_holder):
		_holder.free()
	_holder = null
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A battle of one block of spearmen at `at`, 40 physics frames old. It stands in open order, where
## the drill is done (CloseOrderDrill), so an order to drill starts the drill itself, not the
## opening out to open order that comes first from a closer order. Off the hill it wants open ground
## (`open`): the wood of the default map would slow the men of one wing.
func _stage(seed_value: int, at: Vector2, open: bool = false) -> Unit:
	Replay.forced_seed = seed_value
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": at.x, "y": at.y, "count": 140,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	if open:
		_battle.terrain = []
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	return _battle._units.get_child(0)


## A forward drill under way with its files first and men waiting in their files, beside the
## field's hill as test_explicatio_opening stages it: at the 9 wu close pitch the block stood at
## x 1108, y 470; in open order (36 wu) it stands at x 1108 + 4 x 9 - 4 x 36 = 1000, so its east
## file is as near the rock as it was, with its front rank on the same line, y 470 + 7.5 x 9 -
## 7.5 x 36.
func _stage_forward() -> Unit:
	var u: Unit = await _stage(1948, Vector2(1108.0 + 4.0 * 9.0 - 4.0 * 36.0,
			470.0 + 7.5 * 9.0 - 7.5 * 36.0))
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, DuplicatioMarch.Reading.WALK,
			ExplicatioOpening.Reading.FILES_FIRST)
	for _i in range(120):
		await get_tree().physics_frame
	assert_true(u.explicatio_drill_active() and not u._explicatio_reverse \
			and not u._drill_opening, "precondition: a forward drill under way")
	return u


## A duplicatio under way, its men going back by `march` (a DuplicatioMarch.Reading). The
## explicatio it undoes is held about the centre, as the duplicatio is, so its files open both
## ways and it ends within the frames below in open order.
func _stage_reverse(march: int) -> Unit:
	var u: Unit = await _stage(1966, SPAWN, true)
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.HALF_FILE)
	var ended: bool = false
	for _t in range(1200):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			ended = true
			break
	assert_true(ended, "precondition: the explicatio ended")
	_battle.enqueue_file_double([u.uid], -1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.HALF_FILE, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, march)
	for _t in range(20):
		await get_tree().physics_frame
	assert_true(u._explicatio_reverse and u.explicatio_drill_active(),
			"precondition: the duplicatio under way")
	return u


## A new unit restored from `u`'s snapshot, the plan unread on this frame. Entering the tree
## joins it to the "units" group the battle's tick steps and starts its own processing, so it is
## taken out of the group and stopped, and made no part of any battle: nothing reads or steps it
## but the test.
func _restored(u: Unit) -> Unit:
	if _holder == null:
		_holder = Node.new()
		add_child(_holder)
	var v: Unit = Unit.new()
	_holder.add_child(v)
	v.remove_from_group("units")
	v.set_physics_process(false)
	v.set_process(false)
	v._owning_battle = null
	assert_false(v.is_in_group("units"), "precondition: the battle's tick does not step it")
	v.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(v._explicatio_follow_frame, -1, "precondition: the restore left the plan unread")
	assert_eq(v.soldiers, u.soldiers, "precondition: the men restored")
	return v


## Every script variable of `u` by name, deep-copied so a write into an array in place shows.
func _script_vars(u: Unit) -> Dictionary:
	var out: Dictionary = {}
	for p in u.get_property_list():
		if not (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var v: Variant = u.get(p["name"])
		if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY:
			v = v.duplicate(true)
		elif typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
			v = v.duplicate()
		out[p["name"]] = v
	return out


## The names of the script variables that differ between two copies.
func _changed(before: Dictionary, after: Dictionary) -> Array:
	var out: Array = []
	for field in after:
		if not before.has(field) or typeof(before[field]) != typeof(after[field]) \
				or before[field] != after[field]:
			out.append(field)
	return out


## Read the plan of `u`, and assert it built one for every man and that the put-back leaves every
## script variable as it was. Returns the names of the variables the read changed, and leaves the plan
## read.
func _read_and_check(u: Unit, when: String) -> Array:
	var before: Dictionary = _script_vars(u)
	var kept: Dictionary = DemoPutBack.take(u)
	assert_true(u._refresh_explicatio_follow(u.soldiers), "%s: precondition: a plan" % when)
	assert_eq(u._explicatio_places.size(), u.soldiers,
			"%s: precondition: a place for each man" % when)
	var changed: Array = _changed(before, _script_vars(u))
	assert_true(changed.has("_explicatio_places"), "%s: precondition: the read made a plan" % when)
	DemoPutBack.put_back(u, kept)
	assert_eq(_changed(before, _script_vars(u)), [], "%s: put back as it was" % when)
	u._refresh_explicatio_follow(u.soldiers)
	return changed


## Kill every man of the file `u` has for its guide, one at a time and no more times than it has
## men; the file's number.
func _fell_the_guides_file(u: Unit) -> int:
	var dead_file: int = u._explicatio_stand_file
	for _i in range(u.soldiers):
		if not u._sim_soldier_file.has(dead_file):
			break
		u._sim_soldier_hp[u._sim_soldier_file.find(dead_file)] = 0.0
		SoldierMelee.reap(u, null)
	assert_false(u._sim_soldier_file.has(dead_file), "the guide's file has no man left")
	return dead_file


## The explicatio with its files first: men waiting in their files, then the guide's file fallen.
func test_every_variable_a_forward_plan_read_writes_is_put_back() -> void:
	var u: Unit = await _stage_forward()
	var v: Unit = _restored(u)
	_read_and_check(v, "forward")
	assert_true(v._explicatio_waiting.has(1), "the files-first waiting branch ran")
	var w: Unit = _restored(u)
	var dead_file: int = _fell_the_guides_file(w)
	_read_and_check(w, "forward, the guide's file fallen")
	assert_ne(w._explicatio_guide_file, dead_file, "the plan has a new guide")
	assert_eq(w._explicatio_stand_file, dead_file, "which the read keeps for no later tick")


## The duplicatio walking back: its plan, with no fronts of its own.
func test_every_variable_a_walking_duplicatio_read_writes_is_put_back() -> void:
	var u: Unit = await _stage_reverse(DuplicatioMarch.Reading.WALK)
	var v: Unit = _restored(u)
	var changed: Array = _read_and_check(v, "walking back")
	assert_true(changed.has("_duplicatio_steer"), "the duplicatio's steering points were written")
	assert_true(v._duplicatio_fronts.is_empty(), "walking, no fronts of its own")


## The duplicatio facing about: the one reading that writes the men's fronts.
func test_every_variable_a_facing_about_duplicatio_read_writes_is_put_back() -> void:
	var u: Unit = await _stage_reverse(DuplicatioMarch.Reading.FACE_ABOUT)
	assert_eq(u._duplicatio_march, DuplicatioMarch.Reading.FACE_ABOUT,
			"precondition: the men face about")
	var v: Unit = _restored(u)
	var changed: Array = _read_and_check(v, "facing about")
	assert_true(changed.has("_duplicatio_fronts"), "the fronts were written")
	assert_eq(v._duplicatio_fronts.size(), v.soldiers, "a front for each man")


## The duplicatio with the guide's whole file fallen: the read finds a new guide inline.
func test_every_variable_a_duplicatio_guide_take_up_writes_is_put_back() -> void:
	var u: Unit = await _stage_reverse(DuplicatioMarch.Reading.WALK)
	var v: Unit = _restored(u)
	var dead_file: int = _fell_the_guides_file(v)
	var changed: Array = _read_and_check(v, "duplicatio, the guide's file fallen")
	assert_ne(v._explicatio_guide_file, dead_file, "the plan has a new guide")
	assert_true(changed.has("_explicatio_guide_point"), "the guide's ground was written")
	assert_eq(v._explicatio_stand_file, dead_file, "which the read keeps for no later tick")
