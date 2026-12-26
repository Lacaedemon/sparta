extends GutTest
## A square's centre follows the men it has in contact (SoldierBodies.couple). When those men all
## stand on one side of it and nobody has moved, the centre stays where it is, and the men stay too:
## each keeps his own place (SoldierBodies.step).

const DELTA: float = 1.0 / 60.0
## How far from its men's places the centre may stand in the fight, wu. It read 8 when this was
## written, and 35 with the centre drawn round the whole ring; the men in contact lead the rest.
const OFF := 15.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _block(team: int, n: int) -> Unit:
	var u: Unit = Unit.new()
	u.team = team
	u.max_soldiers = n
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	return u


## A fighting square of 120 men, each on his own place, and two foes touching its right side.
func _square_pressed_on_its_right() -> Unit:
	var u: Unit = _block(0, 120)
	u.set_formation(Unit.FORMATION_SQUARE)
	u.seed_sim_soldiers()
	u.state = Unit.State.FIGHTING
	u.tick_engaged(DELTA)
	var foe: Unit = _block(1, 2)
	foe.seed_sim_soldiers()
	var right: float = -INF
	for p in u._sim_soldier_pos:
		right = maxf(right, p.x)
	var off: float = u.soldier_body_radius() + foe.soldier_body_radius()
	foe._sim_soldier_pos = PackedVector2Array([Vector2(right + off, -off), Vector2(right + off, off)])
	foe.position = Vector2(right + off, 0.0)
	return u


func test_a_square_pressed_on_one_side_keeps_its_centre_while_its_men_stand() -> void:
	var u: Unit = _square_pressed_on_its_right()
	var engaged: PackedInt32Array = u.position_anchor_indices(u.soldiers)
	assert_between(engaged.size(), 1, u.soldiers / 4, "a few of the square's men are in contact")
	for i in engaged:
		assert_gt(u._sim_soldier_pos[i].x, u.position.x, "man %d of them stands on its right side" % i)
	var before: Vector2 = u.position
	for _t in range(30):
		SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, before, Vector2(0.01, 0.01), "no man has moved, nor has the square")


func test_a_square_follows_its_men_driven_back_on_one_side() -> void:
	var u: Unit = _square_pressed_on_its_right()
	var back := Vector2(-3.0, 0.0)
	var driven: PackedInt32Array = u.position_anchor_indices(u.soldiers)
	for i in driven:
		u._sim_soldier_pos[i] += back
	var before: Vector2 = u.position
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, before + back * driven.size() / u.soldiers, Vector2(0.01, 0.01),
			"the centre stays the middle of its men")


## The men step as well as the centre, for ten seconds. Nobody is pushed and nobody is hurt, so a
## square that moves moves by itself: dealt places round the whole ring, the men in contact left
## their side for them and the centre went after them, over 15 wu and still going.
func test_a_square_pressed_on_one_side_does_not_walk_off_by_itself() -> void:
	var u: Unit = _square_pressed_on_its_right()
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for _t in range(600):
		u.state = Unit.State.FIGHTING
		u.tick_engaged(DELTA)
		SoldierBodies.step(u, DELTA)
		SoldierBodies.couple(u, DELTA)
	var furthest: float = 0.0
	for i in range(u.soldiers):
		furthest = maxf(furthest, u._sim_soldier_pos[i].distance_to(stood[i]))
	assert_lt(u.position.length(), 0.1, "its centre is where it was")
	assert_lt(furthest, 0.1, "and so is every man")


## The fight itself: a company sent against the square's right side. Its centre goes where its men
## are pushed and no further than they.
func test_a_square_in_a_fight_stays_with_its_men() -> void:
	const FOUGHT := 400
	Replay.forced_seed = 1
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = [
		{"team": 0, "type": "Spearmen", "x": 600, "y": 600, "count": 120, "facing": [0, 1],
				"formation": Unit.FORMATION_SQUARE},
		{"team": 1, "type": "Infantry", "x": 900, "y": 600, "count": 60, "facing": [-1, 0]}]
	add_child(_battle)
	await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	var foe: Unit = _battle._units.get_child(1)
	assert_eq([u.team, foe.team], [0, 1], "precondition: the square, then its foe")
	_battle._apply_order_cmd({"units": [foe.uid], "x": u.position.x, "y": u.position.y, "target": u.uid})
	for _t in range(900):
		await get_tree().physics_frame
		if u.is_engaged():
			break
	assert_true(u.is_engaged(), "precondition: they meet")
	var worst: float = 0.0
	for _t in range(FOUGHT):
		await get_tree().physics_frame
		worst = maxf(worst, _off_its_men(u))
	gut.p("square in a fight: centre at most %.1f wu off its men, %d men left" % [worst, u.soldiers])
	assert_lt(worst, OFF, "its centre stands amid its men's places")


## How far `u`'s centre stands from where its men, each on his place, would have it.
func _off_its_men(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var off := Vector2.ZERO
	for i in range(u.soldiers):
		off += u._sim_soldier_pos[i] - slots[i]
	return off.length() / u.soldiers
