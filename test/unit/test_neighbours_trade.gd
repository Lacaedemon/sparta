extends GutTest
## Two men of a block re-forming on other files, or on the march, who block each other change places
## when each picks the other, instead of standing pressed against each other for good (NeighboursTrade).

const NEAR := 18.5
const DEST := Vector2(500, 600)
# Longer than 150 Spearmen take to go from 10 files to 21 and march 300 wu; a cap, not a reading.
const ALL_TICKS := 4000
# Longer than 36 Spearmen take to march 300 wu; a cap, not a reading.
const MARCH_TICKS := 2400
const TICK := 1.0 / 60.0

var _battle: Node = null


## One man stands in his place, and the other is ten off his. If they changed, neither would be in a place, but
## the longer walk would be the shorter, so they do. They do not change back, although the two walks
## together would then be the shorter.
func test_two_who_changed_so_that_one_steps_up_do_not_change_back() -> void:
	var here: Array[Vector2] = [Vector2(-20, 46), Vector2(-24, 51)]
	var a := Vector2(-20.2, 43.9)
	var b := Vector2(-13.5, 50.6)
	assert_true(NeighboursTrade.eases_the_longer_walk(here[0], here[1], a, b), "the change")
	assert_false(NeighboursTrade.eases_the_longer_walk(here[0], here[1], b, a), "and back")


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The comrade each man would change with, the men dealt files 0, 1, 2 of one rank unless told. Each
## man felt every comrade within NEAR of him on the last tick, and nobody farther off.
func _picks(here: Array, places: Array, files: Array = [0, 1, 2], ranks: Array = [0, 0, 0]) -> Array:
	var felt: Array = []
	for i in range(here.size()):
		var mine := PackedInt32Array()
		for j in range(here.size()):
			if j != i and (here[i] as Vector2).distance_to(here[j]) <= NEAR:
				mine.append(j)
		felt.append(mine)
	return Array(NeighboursTrade.picks(PackedVector2Array(here), PackedVector2Array(places),
			PackedInt32Array(files), PackedInt32Array(ranks), felt, PackedByteArray([1, 1, 1])))


## Two men pick each other when the place of the one lies past the other, whether the other wants to
## come the other way or stands in his own place already.
func test_men_in_each_others_way_pick_each_other() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(-20, 0)]), [1, 0],
			"each wants past the other")
	assert_eq(_picks([Vector2(0, 0), Vector2(18, 0)], [Vector2(36, 0), Vector2(18, 0)]), [1, 0],
			"the comrade is in his place")


## Nobody picks a change that takes the two of them farther off, or a man he did not feel, or one for
## his own place.
func test_nobody_picks_a_change_for_nothing() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(39, 0)]), [-1, -1],
			"the comrade goes on ahead of him")
	assert_eq(_picks([Vector2(0, 0), Vector2(-9, 0)], [Vector2(30, 0), Vector2(-9, 0)]), [-1, -1],
			"the comrade stands behind him")
	assert_eq(_picks([Vector2(0, 0), Vector2(19, 0)], [Vector2(30, 0), Vector2(19, 0)]), [-1, -1],
			"out of reach")
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(0, 0), Vector2(9, 0)]), [-1, -1],
			"both in their places")


## Each man picks for himself the change that gains the most, so a man may pick one who picks
## another, and then he keeps his place.
func test_each_man_picks_for_himself() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0), Vector2(18, 0)],
			[Vector2(20, 0), Vector2(10, 0), Vector2(-20, 0)]), [2, 2, 0],
			"the middle man picks the last, who picks the first")
	assert_eq(NeighboursTrade.agreed(PackedInt32Array([5, 6, 7]), PackedInt32Array([2, 2, 0])),
			PackedInt32Array([7, 6, 5]), "so the first and the last change, and he does not")
	assert_eq(NeighboursTrade.agreed(PackedInt32Array([5, 6]), PackedInt32Array([1, -1])),
			PackedInt32Array([5, 6]), "nobody changes with a man who picked nobody")


## Of two comrades he would gain as much by, a man picks the one whose place is nearer the front,
## and then the one nearer the left, whatever order the men are listed in.
func test_of_two_alike_he_picks_the_one_nearer_the_front_then_the_left() -> void:
	var here: Array = [Vector2(0, 0), Vector2(9, 0), Vector2(-9, 0)]
	var places: Array = [Vector2(0, 0), Vector2(-9, 0), Vector2(9, 0)]
	assert_eq(_picks(here, places, [1, 0, 2], [1, 1, 0])[0], 2, "nearer the front")
	assert_eq(_picks(here, places, [1, 0, 2], [0, 0, 0])[0], 1, "nearer the left")
	assert_eq(_picks(here, places, [1, 2, 0], [0, 0, 0])[0], 2, "nearer the left, listed last")


## In normal order the men stand a body apart. Two whose places are the wrong way about keep them while
## there is a gap between them, and change once the one is up against the other.
func test_a_man_changes_only_with_a_comrade_he_is_up_against() -> void:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 36,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 6}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, 8)
	for _i in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and u.state == Unit.State.MOVING:
			break
	assert_true(u.has_move_target, "precondition: re-formed, and on the march")
	assert_eq(u._sim_soldier_rank.size(), u.soldiers, "precondition: every man dealt a place")
	var a: int = -1
	var b: int = -1
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 2:
			a = i
		elif u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 3:
			b = i
	u._sim_soldier_file[a] = 3
	u._sim_soldier_file[b] = 2
	var bodies: float = 2.0 * u.soldier_body_radius()
	var away: Vector2 = u._sim_soldier_pos[a] - u._sim_soldier_pos[b]
	assert_gt(away.length(), 1.5 * bodies, "precondition: a gap between them")
	u.send_to_new_places(1.0)
	u._couple_transit.fill(0)   # everyone has come in to his place
	# A gap between them: neither felt the other on the last tick.
	u._sim_felt[a] = PackedInt32Array()
	u._sim_felt[b] = PackedInt32Array()
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_file[a], u._sim_soldier_file[b]], [3, 2], "a file away: no change")
	assert_eq(u._couple_transit.count(1), 0, "and nobody is sent on his way")
	u._sim_soldier_pos[a] = u._sim_soldier_pos[b] + away.normalized() * bodies
	# Up against each other, each felt the other on the last tick.
	u._sim_felt[a] = PackedInt32Array([b])
	u._sim_felt[b] = PackedInt32Array([a])
	u._sim_soldier_role.resize(u.soldiers)
	u._sim_soldier_fell_back.resize(u.soldiers)
	u._sim_soldier_role[a] = 1
	u._sim_soldier_fell_back[b] = 1
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_role[a], u._sim_soldier_role[b]], [0, 1], "the lead of a column goes with the place")
	assert_eq([u._sim_soldier_fell_back[a], u._sim_soldier_fell_back[b]], [1, 0], "and so does having fallen back")
	assert_eq([u._sim_soldier_file[a], u._sim_soldier_file[b]], [2, 3], "up against him: they change")
	assert_eq([u._couple_transit[a], u._couple_transit[b]], [1, 1], "and each is on his way again")
	assert_eq(u._couple_transit.count(1), 2, "nobody else")


## A block at locked shields widened to twice its files: there is no gap between two men in their
## places, so a man who comes in late finds his shut. Every man gets to a place, and the block marches.
func test_a_widened_block_at_locked_shields_forms_and_marches() -> void:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 150,
			"facing": [0, 1], "formation": Unit.FORMATION_TIGHT, "frontage": 10}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, 21)
	var formed: bool = false   # every man on his place when the march began
	for _t in range(ALL_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and not formed:
			formed = u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE)
			assert_true(formed, "it marches with every man on his place")
			break
	assert_true(formed, "the block re-forms")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	assert_eq(held.size(), u.soldiers, "no two men on one place")


## A block quarter-turned and then marched with the reform hold off re-squares as it walks. The
## head of an outer file is held by a man crossing the other way and his file goes on past him; every
## man is on a place by the time the march ends.
func test_a_block_re_squared_on_the_march_leaves_no_man_off_his_place() -> void:
	Replay.forced_seed = 1702
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 700, "y": -200, "count": 36,
			"frontage": 9, "facing": [0, -1], "reform_before_move": false}]
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	u.relational_keeping = false   # men who keep on each other go off as they stand, squaring nothing
	u.quarter_turn(1)
	for _i in range(140):
		await get_tree().physics_frame
	assert_almost_eq(u.facing.x, 1.0, 1e-3, "precondition: turned east")
	_battle.enqueue_order([u.uid], Vector2(1000, -200), -1)
	for _t in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.current_order == null:
			break
	assert_null(u.current_order, "the march ends")
	assert_true(u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE), "every man on his place")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	assert_eq(held.size(), u.soldiers, "and no two men on one place")


## The 36 Spearmen of test_a_man_changes_only_with_a_comrade_he_is_up_against on the march, every man
## come in to his place but men a and b of rank 2, whose files 2 and 3 are the wrong way about and who
## stand up against each other, each having felt the other on the last tick: [unit, a, b].
func _two_up_against() -> Array:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 36,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 6}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, 8)
	for _i in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and u.state == Unit.State.MOVING:
			break
	assert_true(u.has_move_target, "precondition: re-formed, and on the march")
	var a: int = -1
	var b: int = -1
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 2:
			a = i
		elif u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 3:
			b = i
	u._sim_soldier_file[a] = 3
	u._sim_soldier_file[b] = 2
	var away: Vector2 = u._sim_soldier_pos[a] - u._sim_soldier_pos[b]
	u.send_to_new_places(1.0)
	u._couple_transit.fill(0)   # everyone has come in to his place
	u._sim_soldier_pos[a] = u._sim_soldier_pos[b] + away.normalized() * 2.0 * u.soldier_body_radius()
	u._sim_felt[a] = PackedInt32Array([b])
	u._sim_felt[b] = PackedInt32Array([a])
	return [u, a, b]


## A comrade below both of them in the unit's order falls on the tick: the reap closes up whom each
## man felt with the rest of his readings (PushBackFelt.forget), so on the next tick the two, one down
## in the order, still change places.
func test_two_up_against_each_other_change_on_the_tick_after_a_comrade_falls() -> void:
	var got: Array = await _two_up_against()
	var u: Unit = got[0]
	var a: int = got[1]
	var b: int = got[2]
	var d: int = -1
	for i in range(mini(a, b)):
		if u._sim_soldier_file[i] != 2 and u._sim_soldier_file[i] != 3:
			d = i
	assert_gt(d, -1, "precondition: a man of another file stands before both in the order")
	u._sim_soldier_hp[d] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq([u._sim_soldier_pos.size(), u.soldiers, u._sim_felt.size()], [35, 35, 35],
			"setup: he is reaped, and every man's readings close up over him")
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_file[a - 1], u._sim_soldier_file[b - 1]], [2, 3],
			"up against each other: they change")


## Two men are taken off the count (soldiers -=), which leaves the felt lists two too long, and two of
## a reserve join (Unit.append_soldier_bodies), which brings the men back to as many as the lists.
## Nobody has felt a comrade in the new order yet, so nobody changes places on the next tick off lists
## that name men by where they stood before.
func test_a_reserve_joining_leaves_nobody_a_comrade_he_felt() -> void:
	var got: Array = await _two_up_against()
	var u: Unit = got[0]
	var a: int = got[1]
	var b: int = got[2]
	var n: int = u.soldiers
	assert_lt(maxi(a, b), n - 2, "precondition: the two are not among the men taken off")
	for field in ["_sim_soldier_pos", "_sim_body_vel", "_sim_steer", "_sim_soldier_hp", "_sim_prone",
			"_sim_soldier_stamina", "_sim_soldier_broken", "_sim_soldier_weapon_id",
			"_sim_soldier_shield_id", "_sim_soldier_shield_hold_angle", "_sim_soldier_facing"]:
		var men: Variant = u.get(field)
		if men.size() == n:   # the tail trim (SoldierBodies.step), on what it holds for each man
			men.resize(n - 2)
			u.set(field, men)
	var reserve := Unit.new()
	reserve.max_soldiers = 2
	add_child_autofree(reserve)
	reserve.position = u.position
	reserve.seed_sim_soldiers()
	u.append_soldier_bodies(reserve)
	assert_eq(u._sim_soldier_pos.size(), n, "setup: the reserve has joined")
	assert_eq(u._sim_felt, [], "nobody has felt a comrade in the new order")
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_file[a], u._sim_soldier_file[b]], [3, 2], "so nobody changes places")
	assert_eq(u._couple_transit.count(1), 0, "and nobody is sent on his way")


## A hundred foot in the usual order form square. Their bodies end up touching on every side, and with no
## change of places the last ones in stood outside for good, before holes they could not reach.
func test_every_man_of_a_square_comes_to_a_place() -> void:
	Replay.forced_seed = 2117
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 620, "y": 380, "count": 100,
			"facing": [0, -1], "formation": Unit.FORMATION_NORMAL}]
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_formation([u.uid], Unit.FORMATION_SQUARE)
	var home: int = 0
	for _t in range(900):   # twice what it takes them; a cap, not a reading
		await get_tree().physics_frame
		home = 0
		var places: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for i in range(u.soldiers):
			home += 1 if u._sim_soldier_pos[i].distance_to(places[i]) < 1.0 else 0
		if u.in_square() and home == u.soldiers:
			break
	assert_true(u.in_square(), "precondition: they formed square")
	assert_eq(home, 100, "every man stands in a place")
	var cells: Array = Array(u._sim_soldier_square_slot)
	cells.sort()
	assert_eq(cells, range(100), "and no two in the same one")
