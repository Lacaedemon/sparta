extends GutTest
## A block keeping on its men (SoldierKeeping) under a plain march order: the order goes to the
## guide, who walks to his own post in the block laid at the destination (Unit.guide_route), every
## other man keeps on the men he sees, and `position` only reads where they stand
## (SoldierBodies.couple). The march ends when the guide has walked it
## (SoldierKeepingGuide.arrived). Any other order moves the block on the slot grid.

const DT := 1.0 / 60.0
## Float slack on the speed bounds (wu/s): far under any gait.
const SPEED_EPS := 0.05
## How far a halted man may stand off his place (wu): a fortieth of the 18 wu rank pitch.
const SHAPE_TOL := 0.45
## Steps for a march of up to 160 wu at a walk (about 3.6 s) and every rank coming to rest.
const MARCH_STEPS := 900


func _block(uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 32
	u.frontage_override = 4
	add_child_autofree(u)
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.reform_before_move = false
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


func _order(u: Unit, dest: Vector2, gait: int = -1) -> void:
	u.current_order = Order.new_move(dest, 0, gait)
	u.move_target = dest
	u.has_move_target = true
	u.state = Unit.State.MOVING


func _guide(u: Unit) -> int:
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, 32), u.soldier_ranks(32))["guide"]


## Marches `u` on its order for MARCH_STEPS ticks and reads the march: whether the men kept on each
## other on every tick of it, the guide's and the other men's peak speeds, how far `position` ever
## stood off the slot grid laid on the men, and the tick the march ended (-1 if it did not).
func _march(u: Unit) -> Dictionary:
	var guide: int = _guide(u)
	var out := {"kept": true, "guide_peak": 0.0, "peak": 0.0, "readout": 0.0, "ended": -1}
	for s in range(MARCH_STEPS):
		u._physics_process(DT)
		if u.has_move_target:
			out["kept"] = out["kept"] and u.keeps_relationally(32)
		elif out["ended"] < 0:
			out["ended"] = s
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
		out["readout"] = maxf(out["readout"], u.position.distance_to(u.explicatio_grid_position()))
		for i in range(32):
			var key: String = "guide_peak" if i == guide else "peak"
			out[key] = maxf(out[key], u._sim_body_vel[i].length())
	return out


## The block stands on the order's destination in shape, every man at rest on his place.
func _check_halted(u: Unit, dest: Vector2, what: String) -> void:
	var places: PackedVector2Array = SoldierKeeping.targets(u, 32)["places"]
	var off: float = 0.0
	var fastest: float = 0.0
	for i in range(32):
		off = maxf(off, u._sim_soldier_pos[i].distance_to(places[i]))
		fastest = maxf(fastest, u._sim_body_vel[i].length())
	assert_true(off < SHAPE_TOL, "%s: the block stands in shape (worst %.3f wu off)" % [what, off])
	assert_true(fastest < 0.5, "%s: every man has halted (fastest %.3f wu/s)" % [what, fastest])
	assert_true(u.position.distance_to(dest) < SHAPE_TOL,
			"%s: the block stands on the destination (%.3f wu off)" % [what, u.position.distance_to(dest)])
	assert_eq(u.state, Unit.State.IDLE, "%s: the march is done" % what)
	assert_null(u.current_order, "%s: and its order retired" % what)
	assert_eq(u.facing, Vector2.DOWN, "%s: the front never turned" % what)


func test_a_keeping_block_marches_on_its_guide_to_the_order_and_halts() -> void:
	var u := _block(1)
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	_order(u, dest)
	var m: Dictionary = _march(u)
	assert_true(m["kept"], "the men keep on each other for the whole march")
	assert_true(m["ended"] > 0, "the march ends (tick %d)" % m["ended"])
	assert_eq(m["readout"], 0.0, "position is the grid laid on the men on every tick")
	assert_true(m["guide_peak"] <= u.walk_speed * u.formation_speed_factor() + SPEED_EPS,
			"the guide walks (peak %.2f)" % m["guide_peak"])
	assert_true(m["peak"] <= m["guide_peak"] + SPEED_EPS,
			"no man outruns the guide (peak %.2f against %.2f)" % [m["peak"], m["guide_peak"]])
	_check_halted(u, dest, "ahead")


func test_an_oblique_march_keeps_the_front() -> void:
	# The block faces +y, so its left is +x.
	var u := _block(2)
	var dest: Vector2 = u.position + Vector2(60.0, 140.0)
	_order(u, dest)
	var m: Dictionary = _march(u)
	assert_true(m["kept"] and m["ended"] > 0, "the men keep on each other to the end of the march")
	_check_halted(u, dest, "half-left")


func test_a_jog_order_jogs_the_guide() -> void:
	var u := _block(3)
	var dest: Vector2 = u.position + Vector2(0.0, 160.0)
	_order(u, dest, Unit.GAIT_JOG)
	var m: Dictionary = _march(u)
	var jog: float = u.jog_speed * u.formation_speed_factor()
	assert_true(m["guide_peak"] > u.walk_speed + SPEED_EPS and m["guide_peak"] <= jog + SPEED_EPS,
			"the guide jogs (peak %.2f against %.2f)" % [m["guide_peak"], jog])
	assert_true(m["peak"] <= m["guide_peak"] + SPEED_EPS, "no man outruns him")
	_check_halted(u, dest, "jog")


func test_the_guide_stands_until_the_order_reaches_the_men() -> void:
	var u := _block(5)
	_order(u, u.position + Vector2(0.0, 150.0))
	u.start_order_response()
	var guide: int = _guide(u)
	var start: Vector2 = u._sim_soldier_pos[guide]
	var held: int = int(u.order_response_delay / DT) - 1
	for _s in range(held):
		u._physics_process(DT)
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	assert_true(held > 0, "setup: the order takes %d ticks to reach the men" % held)
	assert_true(u._sim_soldier_pos[guide].distance_to(start) < 0.01,
			"the guide stands while the order is on its way (%.3f wu)"
			% u._sim_soldier_pos[guide].distance_to(start))
	for _s in range(60):
		u._physics_process(DT)
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	assert_true(u._sim_soldier_pos[guide].y > start.y + 1.0, "and walks once it has come")


func test_only_a_plain_march_goes_to_the_guide() -> void:
	var u := _block(4)
	_order(u, u.position + Vector2(0.0, 150.0))
	assert_true(u.keeps_relationally(32) and u.marches_on_guide(), "setup: a plain march")
	u.current_order.phase = Order.Phase.REFORM
	assert_false(u.keeps_relationally(32), "a march in phases moves on the slot grid")
	u.current_order.phase = Order.Phase.NONE
	var march: Order = u.current_order
	u.current_order = Order.new_about_face()
	assert_false(u.keeps_relationally(32), "as does any order but a march")
	u.current_order = march
	u.deploy_facing = Vector2.RIGHT
	assert_false(u.keeps_relationally(32), "so does one with a facing to take up on arrival")
	u.deploy_facing = Vector2.ZERO
	var enemy: Unit = Unit.new()
	add_child_autofree(enemy)
	u.target_enemy = enemy
	assert_false(u.keeps_relationally(32), "and one closing with an enemy")
	u.target_enemy = null
	u.has_move_target = false
	assert_true(u.keeps_relationally(32), "with no order at all the men keep on each other")
	assert_eq(u.guide_route(_guide(u)), u.guide_path, "and the guide walks his own path")
