extends GutTest
## The C++ library steps the men of a unit as SoldierBodies.step's own loop does, bit for bit
## (native/README.md): the same made-up block, stepped by each, ends the same. Where the library is not
## built there is nothing to compare, and these tests are pending; the "C++ library" workflow runs them.

const DT := 1.0 / 60.0
const BLOCKS := 160
const TICKS := 4   # enough for what one tick leaves to steer the next
const AT := Vector2(2000.0, 2000.0)   # where every block stands

var _was_enabled: bool = NativeSim.enabled
var _was_field: PathField = null
var _was_ground: GroundField = null


func before_each() -> void:
	_was_field = PathField.active
	_was_ground = GroundField.active


func after_each() -> void:
	NativeSim.enabled = _was_enabled
	PathField.active = _was_field
	GroundField.active = _was_ground
	SimOps.enabled = false
	SimOps.reset()


## The ground of `seed_value`: open, or with rock, trees or slow ground among the men.
func _lay_ground(rng: RandomNumberGenerator) -> void:
	PathField.active = PathField.new(Rect2(0.0, 0.0, 4000.0, 4000.0))
	GroundField.active = null
	var near := Rect2(AT + Vector2(rng.randf_range(-80.0, 20.0), rng.randf_range(-80.0, 20.0)), Vector2(70.0, 50.0))
	match rng.randi_range(0, 4):
		0:
			PathField.active.block_rect(near)
			PathField.active.block_rect(Rect2(near.end, Vector2(30.0, 30.0)))
		1, 2:
			var wood: Array = [{"rect": near.grow(150.0), "type": "forest", "kind": "slow", "speed": 1.0,
					"ground": "woods"}]
			GroundField.active = GroundField.from_terrain(wood)
			GroundField.active.standing = StandingBodies.from_terrain(wood, GroundField.active)
		3:
			PathField.active.set_speed_rect(near, rng.randf_range(0.2, 0.9))


## A block made up from `seed_value`: foot or horse, standing, marching or fighting, its men off their
## places, pushed about, some dead and some broken, and here and there two on one spot.
func _block(rng: RandomNumberGenerator) -> Unit:
	var u := Unit.new()
	u.max_soldiers = rng.randi_range(6, 48)
	u.frontage_override = rng.randi_range(3, 9)
	u.is_cavalry = rng.randf() < 0.2
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
	u.position = AT
	u.relational_keeping = rng.randf() < 0.5
	u.seed_sim_soldiers()
	u.state = [Unit.State.IDLE, Unit.State.MOVING, Unit.State.FIGHTING][rng.randi_range(0, 2)]
	if u.state == Unit.State.MOVING:
		u._approach_velocity = u.facing * rng.randf_range(0.0, u.move_speed)
		u._march_target_frac = rng.randf_range(0.0, 1.5)
		u._body_march_orderly = rng.randf() < 0.7
	if rng.randf() < 0.3:
		u._grid_lag_rate = rng.randf_range(-0.3, 0.3)
	if rng.randf() < 0.6:
		u._standoff_settle_until_tick = Engine.get_physics_frames() + 1000
	if u.state == Unit.State.IDLE and rng.randf() < 0.7:   # a guide's path for the others to keep on
		var turn: Vector2 = AT + u.facing * rng.randf_range(1.0, 60.0)
		u.guide_path = PackedVector2Array([turn, turn + u.facing.orthogonal() * 50.0])
	if rng.randf() < 0.1:   # facings of their own, one of them none
		u._per_soldier_facing = true
		u._sim_soldier_facing[0] = Vector2.ZERO
	_set_about(u, rng)
	_scatter(u, rng, u.file_pitch_wu() * [0.0, 0.3, 1.0, 4.0][rng.randi_range(0, 3)])
	return u


## Set `u` about one of the less common things a block does, or none.
func _set_about(u: Unit, rng: RandomNumberGenerator) -> void:
	match rng.randi_range(0, 8):
		0:   # steps back out of a fight
			u.state = Unit.State.MOVING
			u._withdrawal_peeling = true
			u._engaged_linger = 10.0
		1:
			u.formation_mode = Unit.FORMATION_SQUARE
		2:   # goes to places a deal gave its men, in the hold of an order
			u.is_cavalry = false
			u.relational_keeping = false
			u.state = Unit.State.IDLE
			u.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
			u.set_current_order(Order.new_move(AT + Vector2(0.0, 400.0)))
			u.active_leaf().reform_timer = 1.0
			u._deal_given = true
			u._sim_shut_out.resize(u.soldiers)
			u._sim_shut_out.fill(StandsClear.PRESS_FOR)   # and stands clear of a place still taken
		3, 4:   # a foe stands near some of its men
			u.state = Unit.State.FIGHTING
			u.fights_singly = true
			var foe := Unit.new()
			foe.max_soldiers = 4
			foe.team = 1
			add_child_autofree(foe)
			foe.position = AT + u.facing * rng.randf_range(80.0, 160.0)
			foe.facing = -u.facing
			foe.state = Unit.State.FIGHTING
			foe.seed_sim_soldiers()
			GoesIn.look([u, foe] as Array[Unit])


func _scatter(u: Unit, rng: RandomNumberGenerator, loose: float) -> void:
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i] += Vector2(rng.randf_range(-loose, loose), rng.randf_range(-loose, loose))
		if i > 0 and rng.randf() < 0.04:
			u._sim_soldier_pos[i] = u._sim_soldier_pos[i - 1]
		if rng.randf() < 0.5:
			u._sim_body_vel[i] = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) \
					* rng.randf_range(0.0, 150.0 if rng.randf() < 0.9 else 900.0)
		if rng.randf() < 0.3:
			u._sim_steer[i] = Vector2(rng.randf_range(-20.0, 20.0), rng.randf_range(-20.0, 20.0))
		if rng.randf() < 0.05:
			u._sim_soldier_broken[i] = 1
		if rng.randf() < 0.05:
			u._sim_soldier_hp[i] = 0.0
	if rng.randf() < 0.5:
		u._sim_pressed.resize(u._sim_soldier_pos.size())
		for i in range(0, u._sim_pressed.size(), 3):
			u._sim_pressed[i] = Vector2(rng.randf_range(-20.0, 20.0), 5.0)


## The block of `seed_value` a few ticks on, by the library (`native`) or by the script alone.
func _stepped(seed_value: int, native: bool) -> Dictionary:
	NativeSim.enabled = native
	SimOps.enabled = true
	SimOps.reset()
	SoldierPress.reset()
	SoldierEnemyProximity.reset()   # built once a frame, and both runs fall in one
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_lay_ground(rng)
	var u: Unit = _block(rng)
	u._render_dirty = false
	var first: PackedVector2Array = u._sim_soldier_pos.duplicate()
	# Compared as they are too: a push added to a man's place loses its last bits to rounding.
	var engaged := PackedByteArray()
	engaged.resize(u.soldiers)
	var pushes: PackedVector2Array = SoldierBodies._separate_same_unit(u, u.soldiers,
			u.soldier_world_slots(u.soldiers), engaged, DT)
	for _tick in range(TICKS):
		SoldierBodies.step(u, DT)
	var out: Dictionary = {
		"pushes": pushes.to_byte_array(),
		"pos": u._sim_soldier_pos.to_byte_array(), "vel": u._sim_body_vel.to_byte_array(),
		"to_place": u._sim_to_place.to_byte_array(), "facing": u._sim_soldier_facing.to_byte_array(),
		"stamina": u._sim_soldier_stamina.to_byte_array(), "moved": u._render_dirty,
		"held_up_by": u._held_up_by, "ops": SimOps.take_tick(),
		"does": [u.keeps_relationally(u.soldiers), u._going_in.has(1), GivingGround.under_way(u),
				u.in_square(), OnHisWay.straight_in(u)], "went": u._sim_soldier_pos != first,
	}
	# A square looks at every unit there is: leave it none from the run before.
	for unit: Node in get_tree().get_nodes_in_group("units"):
		unit.free()
	return out


func test_the_library_steps_every_block_as_the_script_does() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var began: int = NativeBodies.stepped
	var runs: Dictionary = {}
	for seed_value in range(BLOCKS):
		var ours: Dictionary = _stepped(seed_value, false)
		NativeSim.enabled = true
		var before: Dictionary = NativeSim.bodies().runs()
		var theirs: Dictionary = _stepped(seed_value, true)
		for key: String in ours:
			assert_true(ours[key] == theirs[key], "block %d: the same %s" % [seed_value, key])
		var after: Dictionary = NativeSim.bodies().runs()
		for pass_name: String in after:
			runs[pass_name] = runs.get(pass_name, 0) + after[pass_name] - before[pass_name]
	assert_eq(runs.size(), 6)
	for pass_name: String in runs:
		assert_gt(runs[pass_name], 0, "the script had the library do its %s" % pass_name)
	assert_eq(NativeBodies.stepped - began, BLOCKS * TICKS, "every block was stepped in C++")


## Were the made-up blocks all of men who stand still, or all about the same thing, the test above would
## agree about little.
func test_the_blocks_move_and_each_does_its_own_thing() -> void:
	var went: int = 0
	var does := PackedInt32Array([0, 0, 0, 0, 0])
	for seed_value in range(BLOCKS):
		var out: Dictionary = _stepped(seed_value, false)
		went += int(out["went"])
		for k in range(does.size()):
			does[k] += int(out["does"][k])
	assert_gt(went, BLOCKS / 2)
	for k in range(does.size()):
		assert_gt(does[k], 2, ["keep on their men", "go in", "give ground", "in square",
				"walk to places dealt them"][k])


## A block whose guide goes at a pace that hangs on where the first man stands, and notes where that is.
class GuidedByTheFirst extends Unit:
	var saw := PackedVector2Array()

	func guide_speed() -> float:
		saw.append(_sim_soldier_pos[0])
		return 10.0 + absf(_sim_soldier_pos[0].x - position.x)


## The guide's pace is asked when his turn comes, once the men before him in the count have stepped.
func test_the_guides_pace_is_asked_when_his_turn_comes() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var runs: Array = []
	for native: bool in [false, true]:
		NativeSim.enabled = native
		var u := GuidedByTheFirst.new()
		u.max_soldiers = 24
		u.relational_keeping = true
		add_child_autofree(u)
		u.position = AT
		u.seed_sim_soldiers()
		u.guide_path = PackedVector2Array([AT + u.facing * 200.0])
		u._sim_soldier_pos[0] -= u.facing * 15.0
		assert_gt(SoldierKeepingGuide.guide_of(u), 0, "precondition: a man steps before the guide")
		for _tick in range(TICKS):
			var before: Vector2 = u._sim_soldier_pos[0]
			SoldierBodies.step(u, DT)
			assert_ne(u.saw[-1], before, "the first man had stepped")
		runs.append([u.saw, u._sim_soldier_pos])
	assert_eq(runs[1], runs[0])


## A guide who stops on his mark with the man behind him in the way keeps another speed than he steps at.
func test_a_guide_stopped_on_his_mark_by_the_man_behind_him_keeps_the_same_speed() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var runs: Array = []
	for native: bool in [false, true]:
		NativeSim.enabled = native
		var u := Unit.new()
		u.max_soldiers = 32
		u.frontage_override = 4
		u.relational_keeping = true
		add_child_autofree(u)
		u.position = AT
		u.seed_sim_soldiers()
		var guide: int = SoldierKeepingGuide.guide_of(u)
		var behind: int = SoldierKeeping.targets(u, 32)["followers"][guide]
		var back: Vector2 = -u.facing
		u._sim_soldier_pos[guide] = u._sim_soldier_pos[behind] \
				- back * (SoldierBodies.standoff_min_sep(u) - 0.05)
		u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + back * 0.02])
		u._sim_body_vel[guide] = back * 5.0
		var began: int = NativeBodies.stepped
		SoldierBodies.step(u, DT)
		assert_eq(NativeBodies.stepped - began, int(native))
		assert_gt(u._sim_body_vel[guide].dot(back), -0.01, "he is not thrown forward")
		runs.append([u._sim_soldier_pos.to_byte_array(), u._sim_body_vel.to_byte_array()])
	assert_true(runs[1] == runs[0], "the library leaves every man where the script does, at his speed")


func test_men_who_follow_another_man_are_left_to_the_script() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	NativeSim.enabled = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_lay_ground(rng)
	var u: Unit = _block(rng)
	# As a drill that opens the block out leaves it, this tick.
	u._explicatio_follow_frame = Engine.get_physics_frames()
	u._explicatio_follow_count = u.soldiers
	u._explicatio_places.resize(u.soldiers)
	var began: int = NativeBodies.stepped
	SoldierBodies.step(u, DT)
	assert_eq(NativeBodies.stepped, began)


func test_the_ground_a_trunk_can_be_seen_from() -> void:
	var bodies := StandingBodies.new()
	bodies._patches.append({"rect": Rect2(100.0, 100.0, 50.0, 50.0), "spacing": 50.0, "radius": 5.0,
			"columns": 1, "rows": 1, "spots": PackedVector2Array([Vector2(125.0, 125.0)])})
	var seen: Array[Rect2] = bodies.ground_within(20.0)
	assert_eq(seen, [Rect2(80.0, 80.0, 90.0, 90.0)] as Array[Rect2])
	assert_eq(bodies.near(Vector2(79.0, 125.0), 20.0).size(), 0, "outside it no body is near")
