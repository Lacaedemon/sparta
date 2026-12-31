extends GutTest
## Who meets a foe in a block whose men have turned where they stand (MenAhead): the ranks nearest the
## way they face, and whoever behind them has a foe before him.

const AT := Vector2(1000.0, 1000.0)


## A block of 24 in 6 files of 4, facing up the field, its men turned `deg` degrees where they stand.
func _block(deg: float, horse: bool = false) -> Unit:
	var u := Unit.new()
	u.max_soldiers = 24
	u.is_cavalry = horse
	add_child_autofree(u)
	u.uid = 1
	u.position = AT
	u.facing = Vector2.UP
	u.set_frontage(6)
	u.seed_sim_soldiers()
	u.facing = u.facing.rotated(deg_to_rad(deg))
	u._formation_angle = wrapf(-deg_to_rad(deg), -PI, PI)
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)
	return u


## One foe at `at`.
func _foe(at: Vector2) -> Unit:
	var f := Unit.new()
	f.max_soldiers = 1
	f.team = 1
	add_child_autofree(f)
	f.uid = 2
	f.position = at
	f.seed_sim_soldiers()
	return f


## How far along the way they face the men of `set` stand at least, and the rest at most.
func _nearest_and_rest(u: Unit, men: PackedInt32Array) -> Vector2:
	var least := INF
	var rest := -INF
	for i in range(u._sim_soldier_pos.size()):
		var along: float = (u._sim_soldier_pos[i] - u.position).dot(u.facing)
		if men.has(i):
			least = minf(least, along)
		else:
			rest = maxf(rest, along)
	return Vector2(least, rest)


func test_the_side_they_face_by_quarters() -> void:
	for pair in [[0.0, 0], [50.0, 0], [60.0, 1], [90.0, 1], [140.0, 1], [170.0, 2], [180.0, 2], [-90.0, -1], [-60.0, -1]]:
		assert_eq(MenAhead.quarters(_block(pair[0])), pair[1], "turned %.0f degrees" % pair[0])


func test_the_front_line_is_the_one_nearest_the_way_they_face() -> void:
	for horse in [false, true]:
		for deg in [0.0, 90.0, 180.0, -90.0]:
			var u: Unit = _block(deg, horse)
			u.attack_range = 10.0   # one rank deep, whichever side it is
			var men: PackedInt32Array = u.engaged_soldier_indices(24, false)
			assert_eq(men.size(), 4 if absf(deg) == 90.0 else 6, "%.0f degrees: one line of them" % deg)
			var d: Vector2 = _nearest_and_rest(u, men)
			assert_gt(d.x, d.y, "%.0f degrees: nobody stands nearer the foe than they" % deg)
			assert_eq(u.contact_soldier_indices(24), men, "%.0f degrees: the same men meet him bodily" % deg)


func test_a_man_behind_with_a_foe_before_him_fights_too() -> void:
	var u: Unit = _block(90.0, true)
	u.attack_range = 10.0
	var line: PackedInt32Array = u.engaged_soldier_indices(24, false)
	var i: int = 0
	while line.has(i):
		i += 1
	# He comes on to the field after they have looked round this frame, and they see him all the same.
	var _f: Unit = _foe(u._sim_soldier_pos[i] + u.facing * 15.0)
	var men: PackedInt32Array = u.engaged_soldier_indices(24, false)
	assert_true(men.has(i), "he has a foe within reach before him")
	for k in line:
		assert_true(men.has(k), "and the front line fights on")


func test_a_foe_at_his_back_is_not_before_him() -> void:
	var u: Unit = _block(90.0, true)
	u.attack_range = 10.0
	var line: PackedInt32Array = u.engaged_soldier_indices(24, false)
	var _f: Unit = _foe(AT - u.facing * 400.0)
	assert_eq(u.engaged_soldier_indices(24, false), line, "nobody else joins in")
	assert_false(SoldierEnemyProximity.has_enemy_within(AT - u.facing * 385.0, 0, 5.0, 10.0, u.facing), "behind")
	assert_true(SoldierEnemyProximity.has_enemy_within(AT - u.facing * 385.0, 0, 5.0, 10.0), "but near")


## Riders who turn to draw off as they strike home still meet the men they ride into.
func test_a_foe_at_his_back_still_meets_him_bodily() -> void:
	var u: Unit = _block(180.0, true)
	u.attack_range = 10.0
	var line: PackedInt32Array = u.engaged_soldier_indices(24, false)
	var i: int = 0
	while line.has(i):
		i += 1
	var _f: Unit = _foe(u._sim_soldier_pos[i] - u.facing * 15.0)
	assert_false(u.engaged_soldier_indices(24, false).has(i), "he does not strike a foe behind him")
	assert_true(u.contact_soldier_indices(24).has(i), "but he does not ride through him either")


## Men are looked up by team: a comrade close by is no foe, whichever team came first.
func test_only_men_of_another_team_count() -> void:
	var u: Unit = _block(0.0)
	var f: Unit = _foe(AT + Vector2(500.0, 0.0))
	SoldierEnemyProximity.rebuild([u, f], -2)
	assert_false(SoldierEnemyProximity.has_enemy_within(AT, 0, 5.0, 10.0), "his own comrades are no foes")
	assert_true(SoldierEnemyProximity.has_enemy_within(AT, 1, 5.0, 10.0), "to the other side they are")
	assert_true(SoldierEnemyProximity.has_enemy_within(f.position, 0, 5.0, 10.0), "and the foe is one to them")
	assert_false(SoldierEnemyProximity.has_enemy_within(f.position, 1, 5.0, 10.0), "but not to his own")


func test_a_block_on_its_own_front_keeps_its_engaged_ranks() -> void:
	var u: Unit = _block(0.0)
	assert_eq(MenAhead.in_reach(u, 24), mini(24, 6 * u.engaged_ranks()), "whole ranks of its front")
	assert_false(MenAhead.off_their_front(u), "they stand as drawn up")


## Horse taken in the flank by foot: once they have turned to face them, riders who can reach a foe strike.
func test_horse_taken_in_the_flank_strike_back() -> void:
	Replay.forced_seed = 1855
	var b: Node = load("res://scenes/Battle.tscn").instantiate()
	b.drill_mode = true
	b.terrain = []
	b.field = Rect2(0, 0, 2000, 2000)
	b.scenario = [
		{"team": 0, "type": "Cavalry", "x": 900, "y": 1000, "count": 36, "facing": [0, -1], "morale": 1000},
		{"team": 1, "type": "Infantry", "x": 1300, "y": 1000, "count": 60, "facing": [-1, 0], "morale": 1000}]
	add_child(b)
	await get_tree().physics_frame
	var u: Unit = b._units.get_child(0)
	var f: Unit = b._units.get_child(1)
	b.enqueue_order([f.uid], u.position, u.uid)
	var able := 0
	var let := 0
	for _t in range(900):
		await get_tree().physics_frame
		if u.state == Unit.State.ROUTING or f.state == Unit.State.ROUTING:
			break
		if not u.is_engaged() or not MenAhead.over_a_flank(u):
			continue
		var n: int = u._sim_soldier_pos.size()
		var men: PackedInt32Array = u.engaged_soldier_indices(n)
		for i in range(n):
			for q in f._sim_soldier_pos:
				var way: Vector2 = q - u._sim_soldier_pos[i]
				if way.length() < u.soldier_reach() and way.dot(u.facing) > 0.0:
					able += 1
					let += int(men.has(i))
					break
	gut.p("riders with a foe before them in reach: %d, let strike: %d" % [able, let])
	assert_gt(able, 200, "sanity: riders have foes in reach")
	assert_gt(let, able * 0.98, "they strike")
	b.free()
	Replay.forced_seed = -1
	await get_tree().physics_frame
