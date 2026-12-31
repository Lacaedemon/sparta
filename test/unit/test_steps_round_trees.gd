extends GutTest
## The trunks and boulders of a map (StandingBodies), and the men who go round them one by one (StepRound):
## no man walks through one, a block's files part and close again, and open ground has none.

const DT := 1.0 / 60.0
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M
const WOOD := Rect2(300, 100, 600, 600)
const MAN: float = Unit.MARK_RADIUS

var _u: Unit


func before_each() -> void:
	PathField.active = PathField.new(Rect2(0, 0, 1600, 800))


func after_each() -> void:
	PathField.active = null
	GroundField.active = null


func _patch(rect: Rect2, ground: String = "woods") -> Dictionary:
	return {"rect": rect, "type": "forest", "kind": "slow", "speed": 1.0, "ground": ground}


func _lay(terrain: Array) -> StandingBodies:
	GroundField.active = GroundField.from_terrain(terrain)
	GroundField.active.standing = StandingBodies.from_terrain(terrain, GroundField.active)
	return GroundField.active.standing


## The bodies of the whole map, as (x, y, radius).
func _all(of: StandingBodies) -> PackedVector3Array:
	return of.near(Vector2(800, 400), 4000.0)


## One trunk at `at`, as broad as an old beech.
func _one(at: Vector2) -> StandingBodies:
	return _trunks_at([at])


## A trunk as broad as an old beech at each of `centres`, each in a square of its own.
func _trunks_at(centres: Array) -> StandingBodies:
	var out := StandingBodies.new()
	for at: Vector2 in centres:
		out._patches.append({"rect": Rect2(at - Vector2(50, 50), Vector2(100, 100)), "spacing": 100.0,
				"radius": 3.3, "columns": 1, "rows": 1, "spots": PackedVector2Array([at]), "trunks": true})
	return out


## How deep the deepest of `unit`'s men stands in a trunk, over the ticks of `ticks`; 0 for none.
func _march(ticks: int) -> float:
	var deepest: float = 0.0
	var all: PackedVector3Array = _all(GroundField.active.standing)
	for t in range(ticks):
		_u._physics_process(DT)
		SoldierBodies.step(_u, DT)
		SoldierBodies.couple(_u, DT)
		if t % 5 == 0:
			for p in _u._sim_soldier_pos:
				for b in all:
					deepest = maxf(deepest, b.z + _u.soldier_body_radius() - p.distance_to(Vector2(b.x, b.y)))
	return deepest


func _block(at: Vector2) -> void:
	_u = Unit.new()
	_u.max_soldiers = 48
	_u.frontage_override = 8
	add_child_autofree(_u)
	_u.uid = 1
	_u.facing = Vector2.RIGHT
	_u.position = at
	_u.reform_before_move = false
	_u.relational_keeping = true
	_u.seed_sim_soldiers()


func test_a_wood_has_a_trunk_to_each_square_of_its_spacing_and_the_same_ones_every_time() -> void:
	var all: PackedVector3Array = _all(_lay([_patch(WOOD)]))
	var side: float = GroundTypes.ground("woods")["obstacle_spacing"]
	assert_eq(side, 4.8 * WU, "authored in metres")
	assert_eq(all.size(), floori(600 / side) * floori(600 / side), "one to each square")
	assert_eq(_all(_lay([_patch(WOOD)])), all, "the same trees in every battle on this map")
	for i in range(all.size()):
		var spot := Vector2(all[i].x, all[i].y)
		assert_true(WOOD.has_point(spot), "inside the wood")
		for j in range(i):
			assert_gt(spot.distance_to(Vector2(all[j].x, all[j].y)), side * (1.0 - StandingBodies.ROAM) - 0.01,
					"a man's way between any two")


func test_open_ground_and_the_woods_of_older_maps_have_none() -> void:
	assert_null(_lay([]), "open ground")
	assert_null(_lay([{"rect": WOOD, "type": "forest", "kind": "slow", "speed": 0.6}]), "a wood with no ground named")
	assert_null(_lay([{"rect": WOOD, "type": "hill", "kind": "block"}]), "rock")


func test_no_trunk_stands_under_a_later_patch_in_a_river_or_in_rock() -> void:
	var terrain: Array = [_patch(WOOD), _patch(Rect2(300, 100, 200, 600), "dirt_road"),
			{"rect": Rect2(700, 100, 200, 600), "type": "hill", "kind": "block"}]
	GroundField.active = GroundField.from_terrain(terrain)
	GroundField.active.rivers.assign(RiverMap.parse([{"rect": [0, 300, 1600, 200], "flow": "x", "depth_m": 0.8,
			"bank_rise_m": 0.2, "bank_run_m": 1.0, "shelf_m": 2.0, "fords": []}])["rivers"])
	var all: PackedVector3Array = _all(StandingBodies.from_terrain(terrain, GroundField.active))
	assert_gt(all.size(), 5, "the rest of the wood keeps its trees")
	for b in all:
		assert_between(b.x, 500.0, 700.0 - b.z, "between the road and the rock")
		assert_eq(GroundField.active.river_depth_at(Vector2(b.x, b.y)), 0.0, "on dry ground")


func test_a_man_bears_off_to_the_side_his_way_already_passes_the_trunk() -> void:
	var tree: StandingBodies = _one(Vector2(100, 0))
	var want := Vector2(30, 0)
	for off in [2.0, -2.0]:
		var goes: Vector2 = StepRound.way(tree, Vector2(80, off), want, MAN, 40.0)
		assert_eq(signf(goes.y), signf(off), "the shorter way round")
		assert_almost_eq(goes.length(), 30.0, 0.001, "at his own pace")
		assert_almost_eq(absf(goes.normalized().cross(Vector2(20, -off))), 3.3 + MAN, 0.001, "just clear of it")
	assert_eq(StepRound.way(tree, Vector2(80, 9), want, MAN, 40.0), want, "his way passes clear of it")
	assert_eq(StepRound.way(tree, Vector2(120, 0), want, MAN, 40.0), want, "it is behind him")
	assert_eq(StepRound.way(tree, Vector2(20, 0), want, MAN, 40.0), want, "too far off to bear off yet")
	assert_eq(StepRound.way(tree, Vector2(80, 0), Vector2.ZERO, MAN, 40.0), Vector2.ZERO, "he stands")


func test_he_sees_it_two_metres_off_unless_told_otherwise() -> void:
	assert_eq(StepRound.LOOK, 40.0, "2 m")
	assert_eq((autofree(Unit.new()) as Unit).obstacle_look, StepRound.LOOK)


func test_a_man_whose_place_is_at_a_trunk_stops_beside_it() -> void:
	var tree: StandingBodies = _one(Vector2(100, 0))
	var want := Vector2(30, 0)
	assert_eq(StepRound.way(tree, Vector2(80, 1), want, MAN, 40.0, Vector2(18, 0), true), want, "no circling it")
	assert_ne(StepRound.way(tree, Vector2(80, 1), want, MAN, 40.0, Vector2(18, 0), false), want, "on the march he goes round")


func test_a_man_who_overlaps_a_trunk_walks_out_of_it() -> void:
	var tree: StandingBodies = _one(Vector2(100, 0))
	var goes: Vector2 = StepRound.way(tree, Vector2(96, 0), Vector2(30, 0), MAN, 40.0, Vector2.ZERO, false, 25.0)
	assert_almost_eq(goes.x, -25.0, 0.001, "straight out at a walk")
	assert_almost_eq(goes.y, 0.0, 0.001)
	assert_eq(StepRound.way(tree, Vector2(100, 0), Vector2.ZERO, MAN, 40.0, Vector2.ZERO, false, 25.0), Vector2(25, 0),
			"from its very middle he takes some way out")
	var from := Vector2(96, 0)
	assert_eq(tree.held_off(from, Vector2(95, 0), MAN), Vector2(95, 0), "his step out stands")
	assert_almost_eq(tree.held_off(from, Vector2(98, 0), MAN).x, 96.0, 0.001, "he is carried no deeper")
	assert_almost_eq(tree.held_off(Vector2(80, 0), Vector2(98, 0), MAN).x, 100.0 - 3.3 - MAN, 0.001, "and none is carried in")
	assert_almost_eq(tree.held_off(Vector2(80, 0), Vector2(100, 0), MAN).x, 100.0 - 3.3 - MAN, 0.001)


## A man carried into a trunk is held off it and stopped; his legs, if they have strength, load it,
## and a man with none presses nothing into it.
func test_a_press_does_not_push_a_man_into_a_trunk() -> void:
	for strength: float in [30.0, 0.0]:
		GroundField.active = GroundField.from_terrain([])
		GroundField.active.standing = _one(Vector2(100, 0))
		var c := SoldierPushBack.Crowd.new()
		c.add_group(9.0, [] as Array[Rect2])
		var at := Vector2(100.0 - 3.3 - MAN, 0)
		c.add(at, at + Vector2(2, 0), Vector2(120, 0), 80.0, MAN, strength, 0, 0, false, false)
		var heat := PackedByteArray([0])
		PushBackHold._trunks(c, heat)
		assert_almost_eq(c.pos[0].x, at.x + 2.0, 0.001, "nobody moved him this pass")
		heat[0] = 1
		PushBackHold._trunks(c, heat)
		assert_almost_eq(c.pos[0].x, at.x, 0.001, "the trunk holds him")
		assert_almost_eq(c.vel[0].x, 0.0, 0.001, "and stops him")
		SoldierSqueeze.solve(c, PackedInt32Array(), PackedInt32Array(), DT)   # his legs load the trunk
		if strength > 0.0:
			assert_gt(c.compression[0], 0.0, "he is squeezed against it")
		else:
			assert_eq(c.compression[0], 0.0, "with no strength he presses nothing into it")


## A man the trunk held off it this pass (PushBackHold._trunks) is held fast into it, one way only
## (PushBackHold.trunk_holds, PressHolds.of): the way from him to its centre.
func test_a_man_the_trunk_held_off_is_held_fast_into_it() -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = _one(Vector2(100, 0))
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	var at := Vector2(100.0 - 3.3 - MAN, 0)
	c.add(Vector2(80, -6), Vector2(99, -2), Vector2(120, 0), 80.0, MAN, 0.0, 0, 0, false, false)
	c.add(at, at, Vector2.ZERO, 80.0, MAN, 0.0, 0, 0, false, false)
	PushBackHold._trunks(c, PackedByteArray([1, 1]))
	var into: Vector2 = (Vector2(100, 0) - c.pos[0]).normalized()
	assert_almost_eq(c.pos[0].distance_to(Vector2(100, 0)), 3.3 + MAN, 0.001, "setup: held off it")
	assert_eq(c.trunk_by[0].size(), 1, "one trunk held him")
	assert_eq(Vector2(c.trunk_by[0][0].x, c.trunk_by[0][0].y), Vector2(100, 0), "the trunk that held him")
	assert_almost_eq(c.trunk_by[0][0].z, 3.3 + MAN, 0.001, "and how far from its centre")
	assert_eq(PushBackHold.trunk_holds(c, 0), PackedVector2Array([into]), "held from going into it")
	assert_eq(PushBackHold.trunk_holds(c, 1), PackedVector2Array(), "merely standing by it, not held")
	var holds := PressHolds.of(c, PackedInt32Array(), PackedInt32Array())
	assert_eq(holds.way, PackedVector2Array([into]), "one hold, into the trunk, for him alone")
	assert_eq(holds.first, PackedInt32Array([0, -1]), "and none for the man standing by it")


## A man held into a trunk stops a comrade only that way (SoldierPressStop._against): one coming on
## at him from behind, his body bearing on him toward the trunk, keeps no speed into him and is held
## fast in turn; one going past him across the line to the trunk, and one stepping away from him,
## go on as they were, not held.
func test_a_man_held_into_a_trunk_stops_a_comrade_only_that_way() -> void:
	var t := 2.0 * MAN
	for case: Array in [[Vector2(-t, 0), Vector2(30, 0), Vector2.ZERO, 1, "from behind, into him"],
			[Vector2(0, t), Vector2(0, -30), Vector2(0, -30), 0, "across, past him"],
			[Vector2(-t, 0), Vector2(-30, 0), Vector2(-30, 0), 0, "away from him"]]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(9.0, [] as Array[Rect2])
		var at := Vector2(100.0 - 3.3 - MAN, 0)
		c.add(at, at, Vector2.ZERO, 80.0, MAN, 0.0, 0, 0, false, false)
		c.trunk_by[0] = PackedVector3Array([Vector3(100, 0, 3.3 + MAN)])
		var v: Vector2 = case[1]
		var to: Vector2 = at + case[0]
		c.add(to - v * DT, to, v, 80.0, MAN, 0.0, 0, 0, false, false)
		var none := PackedByteArray([0])
		SoldierPressStop.settle(c, PackedInt32Array([0, 1]), PackedInt32Array([0]), none, none)
		assert_eq(c.vel[1], case[2], "%s: his speed" % case[4])
		assert_eq(c.held_fast, PackedByteArray([1, case[3]]), "%s: who is held fast" % case[4])


## The trunk lets a man go once he is carried off its surface by more than the roundoff of where he
## stands (PushBackRoundoff.at); within it he stays held, wherever round it he stands. A fallen man
## it held off is held by nothing.
func test_the_trunk_holds_a_man_only_while_he_stands_on_it() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	var clear: float = 3.3 + MAN
	var roundoff: float = PushBackRoundoff.at(Vector2(100, 0))
	var cases: Array = [   # where round it he stands, how far off its surface, held, why
		[Vector2.LEFT, 0.0, true, "on its surface"],
		[Vector2.DOWN, 0.5 * roundoff, true, "round it, within the roundoff"],
		[Vector2.LEFT, 4.0 * roundoff, false, "carried off it, let go"],
		[Vector2.LEFT, -4.0 * roundoff, false, "carried into it past the roundoff, let go"]]
	for case: Array in cases:
		var side: Vector2 = case[0]
		var at: Vector2 = Vector2(100, 0) + side * (clear + case[1])
		var k: int = c.add(at, at, Vector2.ZERO, 80.0, MAN, 0.0, 0, 0, false, false)
		c.trunk_by[k] = PackedVector3Array([Vector3(100, 0, clear)])
		var held := PackedVector2Array([-side]) if case[2] else PackedVector2Array()
		assert_eq(PushBackHold.trunk_holds(c, k), held, case[3])
	var fallen: int = c.add(Vector2(100 - clear, 0), Vector2(100 - clear, 0), Vector2.ZERO, 80.0, MAN,
			0.0, 0, 0, false, false, true)
	c.trunk_by[fallen] = PackedVector3Array([Vector3(100, 0, clear)])
	assert_eq(PressHolds.of(c, PackedInt32Array(), PackedInt32Array()).first[fallen], -1,
			"fallen, the trunk does not hold him")


## Each trunk that holds a man off it in a tick is kept (Crowd.trunk_by): held off one in one pass
## and carried into another in a later pass, he has both, and the one he no longer stands on lets
## him go.
func test_every_trunk_that_held_a_man_this_tick_is_kept() -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = _trunks_at([Vector2(100, 0), Vector2(200, 0)])
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	c.add(Vector2(80, 0), Vector2(99, 0), Vector2(120, 0), 80.0, MAN, 0.0, 0, 0, false, false)
	PushBackHold._trunks(c, PackedByteArray([1]))
	c.pos[0] = Vector2(199, 0)   # contact carries him on into the second
	PushBackHold._trunks(c, PackedByteArray([1]))
	assert_eq(c.trunk_by[0].size(), 2, "both trunks that held him are kept")
	assert_eq(PushBackHold.trunk_holds(c, 0), PackedVector2Array([Vector2.RIGHT]),
			"held into the one he stands on, not the one he left")


## A man whose step ends on a trunk's surface from outside it, where the float32 roundoff puts him a
## hair inside it (a trunk at x = 1000), is held off it to where he already stands: the trunk moves
## him nowhere, so it neither holds him nor is kept as a trunk that held him (StandingBodies.held_off).
func test_a_trunk_that_moves_a_man_nowhere_does_not_hold_him() -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = _one(Vector2(1000, 0))
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	var at := Vector2(1000.0 - 3.3 - MAN, 0)
	c.add(Vector2(980, 0), at, Vector2(60, 0), 80.0, MAN, 0.0, 0, 0, false, false)
	var body: Vector3 = GroundField.active.standing.near(at, 20.0)[0]
	assert_lt(c.pos[0].distance_to(Vector2(1000, 0)), c.radius[0] + body.z,
			"setup: the roundoff leaves him a hair inside it")
	PushBackHold._trunks(c, PackedByteArray([1]))
	assert_eq(c.pos[0], at, "he stands where his step left him")
	assert_eq(c.trunk_by[0].size(), 0, "no trunk is kept as having held him")
	assert_eq(PressHolds.of(c, PackedInt32Array(), PackedInt32Array()).first[0], -1, "nor holds him")


## A man on a trunk's centre, but for the roundoff, is held into it no way: no line runs from him
## to its centre, as none runs between two men on one point (PushBackTouch.touching), and a way of
## zero would read as held every way (PressHolds.ANY_WAY).
func test_a_man_on_a_trunks_centre_is_held_into_it_no_way() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	var roundoff: float = PushBackRoundoff.at(Vector2(100, 0))
	for at: Vector2 in [Vector2(100, 0), Vector2(100.0 + 0.5 * roundoff, 0)]:
		var k: int = c.add(at, at, Vector2.ZERO, 80.0, MAN, 0.0, 0, 0, false, false)
		c.trunk_by[k] = PackedVector3Array([Vector3(100, 0, 0.5 * roundoff)])
		assert_eq(PushBackHold.trunk_holds(c, k), PackedVector2Array(), "at %s: held into it no way" % at)
	assert_eq(PressHolds.of(c, PackedInt32Array(), PackedInt32Array()).way.size(), 0, "nobody is held")


## A man wedged between two trunks that both held him off them is held fast into each, one hold
## per trunk (PressHolds.of), as the rock holds him off each face of a corner.
func test_a_man_wedged_between_two_trunks_is_held_into_each() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [] as Array[Rect2])
	var clear: float = 3.3 + MAN
	var at := Vector2(100.0 - sqrt(clear * clear - 25.0), 0)   # on both surfaces
	c.add(at, at, Vector2.ZERO, 80.0, MAN, 0.0, 0, 0, false, false)
	c.trunk_by[0] = PackedVector3Array([Vector3(100, -5, clear), Vector3(100, 5, clear)])
	var ways := PackedVector2Array([(Vector2(100, -5) - at).normalized(),
			(Vector2(100, 5) - at).normalized()])
	assert_eq(PushBackHold.trunk_holds(c, 0), ways, "held into each")
	var holds := PressHolds.of(c, PackedInt32Array(), PackedInt32Array())
	assert_eq(holds.way.size(), 2, "two holds, one per trunk")


func test_a_block_parts_round_the_trees_and_is_whole_again_beyond_them() -> void:
	_lay([_patch(WOOD)])
	_block(Vector2(200, 400))
	_march(2)
	var stood: PackedVector2Array = _u._sim_soldier_pos.duplicate()
	var dest := Vector2(1100, 400)
	_u.orders.assign([Order.new_move(dest, 0, Unit.GAIT_WALK)])
	_u.current_order = _u.orders[0]
	_u.move_target = dest
	_u.has_move_target = true
	_u.state = Unit.State.MOVING
	var strayed: float = 0.0
	var deepest: float = 0.0
	for _i in range(26):
		deepest = maxf(deepest, _march(100))
		for i in range(48):
			strayed = maxf(strayed, absf(_u._sim_soldier_pos[i].y - stood[i].y))
	assert_lt(deepest, 0.01, "no man walked through a tree")
	assert_gt(strayed, 5.0, "men left their line to go round")
	assert_lt(_u.position.distance_to(dest), 2.0, "the block came through")
	for i in range(48):
		assert_lt((_u._sim_soldier_pos[i] - _u.position).distance_to(stood[i] - Vector2(200, 400)), 2.0,
				"man %d is in his place again" % i)


func test_routed_men_run_round_the_trees() -> void:
	_lay([_patch(WOOD)])
	_block(Vector2(420, 400))
	_march(120)
	_u.rally_morale_threshold = 1000.0   # none rallies
	_u.rout_time = 1000.0
	_u.morale = 0.0
	_u._rout()
	var ran_from: Vector2 = _u._sim_soldier_pos[0]
	assert_lt(_march(400), 0.01, "none runs through a tree")
	assert_gt(_u._sim_soldier_pos[0].distance_to(ran_from), 60.0, "and they do get away")


func test_a_rider_in_a_chase_swings_round_a_tree() -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = _one(Vector2(530, 401))
	_u = Unit.new()
	_u.max_soldiers = 1
	_u.is_cavalry = true
	add_child_autofree(_u)
	_u.position = Vector2(500, 400)
	_u.seed_sim_soldiers()
	_u._sim_soldier_pos[0] = Vector2(500, 400)
	_u._sim_body_vel[0] = Vector2(60, 0)
	_u._sim_chase_dir = PackedVector2Array([Vector2.RIGHT])
	SoldierPursuitStep.step(_u, 1, {}, DT)
	assert_lt(_u._sim_body_vel[0].y, 0.0, "on the side his way passes it")
	assert_gt(_u._sim_body_vel[0].x, 0.0, "and still after his man")


func test_the_ground_table_wants_a_breadth_for_what_stands_on_the_ground() -> void:
	for breadth in [0.0, 5.0]:
		var raw := {"default": "a", "types": {"a": {"terrain_factor": 1.0, "water_depth_m": 0.0, "foot_friction": 1.0,
				"obstacle_spacing_m": 5.0, "obstacle_diameter_m": breadth}}}
		assert_string_contains(str(GroundTable.parse_table(raw).get("error", "")), "breadth")


func test_trunks_and_boulders_are_drawn() -> void:
	var boulders: Dictionary = _patch(Rect2(1000, 100, 300, 300), "boulders")
	boulders["type"] = "hill"
	var standing: StandingBodies = _lay([_patch(WOOD), boulders])
	var on := Node2D.new()
	on.draw.connect(func() -> void: StandingArt.draw(on, standing))
	add_child_autofree(on)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(standing._patches.map(func(p: Dictionary) -> bool: return p["trunks"]), [true, false], "wood brown, stone grey")
