extends GutTest
## A block whose men keep on each other marches by the flank where it keeps its front though its way lies off
## it (GuideFlank): each man turns in his place, they walk off as they stand, and turn to their front again.

## Rock close before the block: it can wheel to neither side, and its way goes round one end or the other.
const ROCK := Rect2(400, 380, 540, 60)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Forty spearmen in ten files at (640, 300), facing south, who keep on each other, by `rock`.
func _start(rock: Rect2 = ROCK) -> Unit:
	Replay.forced_seed = 2336
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []   # open ground: a trunk in a man's way is not what these are about
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 640, "y": 300, "count": 40, "frontage": 10,
			"facing": [0, 1], "file_major_reform": true, "relational_keeping": true}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	PathField.active.block_rect(rock)
	return Array(_battle._units.get_children()).filter(func(o: Node) -> bool: return o is Unit)[0]


## The least that any man of `u` looks along `way` (1: all of them look straight along it).
func _least(u: Unit, way: Vector2) -> float:
	return Array(u._sim_soldier_facing).map(func(f: Vector2) -> float: return f.dot(way)).min()


## How far the farthest man of `u` stands off the place he keeps by the men beside and before him.
func _off(u: Unit) -> float:
	var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
	var guide: int = SoldierKeepingGuide.guide_of(u)
	var out: float = 0.0
	for i in range(u.soldiers):
		if i != guide:
			out = maxf(out, u._sim_soldier_pos[i].distance_to(places[i]))
	return out


## The least that any man of `u` who walks at half a walk or more looks along the way he goes.
func _least_ahead(u: Unit) -> float:
	var out: float = 1.0
	for i in range(u.soldiers):
		if u._sim_body_vel[i].length() > 0.5 * u.walk_speed:
			out = minf(out, u._sim_body_vel[i].normalized().dot(u._sim_soldier_facing[i]))
	return out


## The mark lies beyond the rock: the block goes along it by the flank, and past its end by its front.
func test_the_men_turn_to_the_flank_and_march_that_way() -> void:
	var u: Unit = await _start()
	var dest := Vector2(560, 660)
	_battle.enqueue_order([u.uid], dest, -1)
	var ahead: float = 1.0
	var off: float = 0.0
	var by_flank: float = 0.0   # how far it goes with every man looking to the flank, its front kept
	var took: int = 0
	while u.current_order != null and took < 2800:
		var was: Vector2 = u.position
		await get_tree().physics_frame
		took += 1
		ahead = minf(ahead, _least_ahead(u))
		off = maxf(off, _off(u))
		if _least(u, Vector2.LEFT) > 0.9999 and u.facing == Vector2.DOWN:
			by_flank += was.x - u.position.x
	for _i in range(90):
		await get_tree().physics_frame
	gut.p([took, ahead, off, by_flank, u.position, u.facing])
	assert_lt(took, 2800, "its march ends")
	assert_lt(u.position.distance_to(dest), 0.45, "on its mark")
	assert_gt(by_flank, 200.0, "along the rock it goes by the flank")
	assert_gt(ahead, cos(deg_to_rad(50.0)), "every man walks about the way he looks")
	assert_lt(off, 0.2 * u.file_pitch_wu(), "every man stays by the men he keeps on")
	assert_gt(_least(u, u.facing), 0.9999, "and all look to the front again")


## A new order finds the men marching by the flank: they turn to the other flank before they walk there.
func test_a_new_order_on_the_march_turns_them_before_they_go() -> void:
	var u: Unit = await _start()
	_battle.enqueue_order([u.uid], Vector2(560, 660), -1)
	for _i in range(200):
		await get_tree().physics_frame
	assert_gt(_least(u, Vector2.LEFT), 0.99, "setup: they march by the flank")
	_battle.enqueue_order([u.uid], Vector2(860, 660), -1)
	var ahead: float = 1.0
	for _i in range(300):
		await get_tree().physics_frame
		ahead = minf(ahead, _least_ahead(u))
	assert_gt(u._sim_body_vel[0].x, 0.9 * u.walk_speed, "setup: they march the other way")
	assert_gt(_least(u, Vector2.RIGHT), 0.99, "they look that way")
	assert_gt(ahead, cos(deg_to_rad(50.0)), "no man walks there before he has turned")


## Settled for a leg that ends `way` off: how many quarters the men turn.
func _quarters(u: Unit, way: Vector2) -> int:
	u.move_target = u.position + way
	u.guide_aside_mark = Vector2.INF
	GuideFlank.take_up(u, way)
	return roundi(u.guide_aside / (PI * 0.5))


func test_which_way_the_men_turn() -> void:
	var u: Unit = await _start()
	assert_eq(_quarters(u, Vector2(-300, 0)), 1, "to the right for a mark on that flank")
	assert_eq(_quarters(u, Vector2(300, 0)), -1, "to the left for one on the other")
	assert_eq(absi(_quarters(u, Vector2(0, -300))), 2, "about for one behind")
	assert_eq(_quarters(u, Vector2(-190, 200)), 0, "not for a slant of less than half a right angle")
	assert_eq(_quarters(u, Vector2(-39, 0)), 0, "nor for a couple of steps")
	assert_eq(absi(_quarters(u, Vector2(0, -20))), 2, "but about for them, their ranks closed")
	u.guide_sidesteps = 30.0
	assert_eq(_quarters(u, Vector2(-39, 0)), 1, "unless told to turn for less")


func test_the_turn_is_settled_once_a_leg_and_anew_for_a_new_order() -> void:
	var u: Unit = await _start()
	_quarters(u, Vector2(-300, 0))
	GuideFlank.take_up(u, Vector2(-10, 0))
	assert_almost_eq(u.guide_aside, PI * 0.5, 1e-6, "near the leg's end they still go by the flank")
	u.start_order_response()
	GuideFlank.take_up(u, Vector2(-10, 0))
	assert_eq(u.guide_aside, 0.0, "a new order to the same mark is settled from where they stand")


## Rock stands before the men who would swing: the block sets off by the flank, and wheels once clear of it.
func test_the_men_look_to_their_front_before_the_block_wheels() -> void:
	var u: Unit = await _start(Rect2(600, 380, 400, 60))
	_battle.enqueue_order([u.uid], Vector2(340, 500), -1)
	var by_flank: int = 0
	var swung_turned: float = 0.0
	for _i in range(900):
		var front: Vector2 = u.facing
		await get_tree().physics_frame
		by_flank += int(_least(u, Vector2.LEFT) > 0.9999)
		if u.facing != front:
			swung_turned = maxf(swung_turned, absf(u._turned_aside))
	assert_gt(by_flank, 60, "setup: it sets off by the flank")
	assert_gt(absf(u.facing.angle_to(Vector2.DOWN)), 0.5, "setup: it has wheeled")
	assert_eq(swung_turned, 0.0, "no man is turned aside while it wheels")


## `u`'s men stand turned by `quarters` off their front.
func _turn(u: Unit, quarters: int = 1) -> void:
	u._turned_aside = quarters * PI * 0.5
	u._sim_soldier_facing.fill(Vector2.LEFT * quarters)


## A new guide walks the old one's line moved across the block's front, however the men are turned.
func test_the_guides_role_passes_by_the_front_not_by_the_looks() -> void:
	var u: Unit = await _start()
	_turn(u)
	var right: int = SoldierKeepingGuide.guide_of(u)
	var left: int = SoldierKeepingGuide.leads_from(u, false)
	u.guide_path = PackedVector2Array([Vector2(500, 500)])
	SoldierKeepingGuide.lead_from(u, false)
	assert_almost_eq(u.guide_path[0].x, 500.0 + u._sim_soldier_pos[left].x - u._sim_soldier_pos[right].x, 0.01, "across the front")
	assert_almost_eq(u.guide_path[0].y, 500.0, 0.01, "and not along it")
	_turn(u, -1)
	u.guide_awaits_right = true
	SoldierKeepingGuide.give_to_the_right(u, 1.0 / 60.0)
	assert_eq(SoldierKeepingGuide.guide_of(u), right, "the right-hand leader stands level, and takes it back")


func test_men_turned_aside_come_back_to_their_front_off_the_guides_march() -> void:
	const DT := 1.0 / 60.0
	var u: Unit = await _start()
	u._sim_body_vel.fill(Vector2(-u.walk_speed, 0))
	_turn(u)
	GuideFlank.faces(u, u.soldiers, DT)
	assert_almost_eq(u._turned_aside, PI * 0.5, 1e-6, "men on the move halt before they turn")
	u.relational_keeping = false
	u.has_move_target = true
	GuideFlank.faces(u, u.soldiers, DT)
	assert_almost_eq(u._turned_aside, PI * 0.5 - Unit.TURN_RATE * DT, 1e-6, "sent off on the slot grid they turn as they go")
	u.state = Unit.State.FIGHTING
	assert_eq(GuideFlank.faces(u, u.soldiers, DT)[0], u.facing, "in a fight each looks to his front at once")
	assert_eq(u._turned_aside, 0.0)
	u.state = Unit.State.IDLE
	u._turned_aside = 1.0
	u._per_soldier_facing = true
	SoldierBodies.step(u, DT)
	assert_eq(u._turned_aside, 0.0, "and men whose facings are their own are turned off no front")
