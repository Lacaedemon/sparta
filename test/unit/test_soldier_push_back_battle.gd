extends GutTest
## Body contact in whole battles (SoldierPushBack.resolve run by Battle's soldier tick): a block
## drilled open against the hill's rock face, and a block pressed back onto the comrades standing
## behind it, with no rock. In each, no body overlaps another at any tick and the men pressed
## report it in their compression.

## What the solver's last pass may leave of an overlap in a press dozens of men deep, wu: 1.25 cm,
## under 3% of a body's width. Its passes are a convergence count (SoldierPushBack.ITERATIONS).
const SLACK := 0.25

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _start(scenario: Array, drill: bool, seed_run: int) -> Array[Unit]:
	Replay.forced_seed = seed_run
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = drill
	_battle.scenario = scenario
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Run `ticks` physics frames, reading every 2nd: the deepest any body of `units` went into
## another ("overlap"), the most any man was pressed with ("pressed"), and the most men inside
## the rock on any tick ("in_rock").
func _watch(units: Array[Unit], ticks: int) -> Dictionary:
	var out := {"overlap": 0.0, "pressed": 0.0, "in_rock": 0}
	for t in range(ticks):
		await get_tree().physics_frame
		if t % 2 != 0:
			continue
		for u in units:
			if not is_instance_valid(u) or u._sim_soldier_pos.is_empty():
				continue
			out["overlap"] = maxf(out["overlap"], SoldierPushBack.deepest_overlap(u, units))
			out["pressed"] = maxf(out["pressed"], DemoState.compression_max(u._sim_compression))
			out["in_rock"] = maxi(out["in_rock"],
					DemoState.soldiers_in_block_terrain(u._sim_soldier_pos, PathField.active))
	return out


## The control: a block standing in close order, nobody pushing anybody, presses on none of its
## men, so what the stagings below read as pressed is a press.
func test_a_block_standing_in_close_order_presses_on_nobody() -> void:
	var units: Array[Unit] = await _start([{"team": 0, "type": "Spearmen", "x": 600, "y": 600,
			"count": 140, "facing": [0, 1]}], true, 0)
	var seen: Dictionary = await _watch(units, 240)
	gut.p("standing: %s" % seen)
	assert_lte(seen["overlap"], SLACK, "no body went into another")
	assert_lt(seen["pressed"], 1.0, "and nobody was pressed")


## The staging that showed the crush: a deep block of spearmen at the foot of the hill opens its
## files toward the rock face, and the men driven against the face are pressed between the rock
## and the men behind them.
func test_a_block_opened_against_the_rock_face_keeps_every_body_apart() -> void:
	var units: Array[Unit] = await _start([{"team": 0, "type": "Spearmen", "x": 1108, "y": 460,
			"count": 140, "facing": [0, 1]}], true, 0)
	var u: Unit = units[0]
	assert_true(PathField.active != null and PathField.active.has_block_terrain(),
			"precondition: the hill's rock is on the field")
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.HALF_FILE, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, DuplicatioMarch.Reading.WALK,
			ExplicatioOpening.Reading.TOGETHER)
	var seen: Dictionary = await _watch(units, 900)
	gut.p("rock face: %s" % seen)
	assert_lte(seen["overlap"], SLACK, "no body went into another")
	assert_gt(seen["pressed"], SoldierPushBack.strength_of(u, u.combat_profile()["mass"]),
			"the men against the rock were pressed with more than one man's push")
	assert_eq(seen["in_rock"], 0, "and none was pushed into the rock")


## Rank order within each file of `u`, read off where its men stand: how many men stand ahead of
## the man one rank before them in their own file, along the block's facing.
func _out_of_rank(u: Unit) -> int:
	var n: int = u._sim_soldier_pos.size()
	if u._sim_soldier_file.size() != n or u._sim_soldier_rank.size() != n:
		return 0
	var at := {}   # [file, rank] -> man
	for i in range(n):
		at[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	var front: Vector2 = u.facing.normalized()
	var out: int = 0
	for key: Vector2i in at:
		var ahead: Vector2i = key - Vector2i(0, 1)
		if at.has(ahead) and (u._sim_soldier_pos[at[key]] - u._sim_soldier_pos[at[ahead]]).dot(
				front) > 0.0:
			out += 1
	return out


## #2103: a block marching in open order halts short of a friendly block standing across its way.
## Its front rank stops short of the friends' bodies and the ranks behind come up on them; no man
## goes past the man ahead of him in his file, so rank order holds in every file on every tick.
## The rule of the road (SoldierPushBack._give_way, either man stopped short of the other) sends a
## walker round a comrade who stands; this checks it does not send a rear rank round its own front.
func test_a_block_in_open_order_halted_short_keeps_rank_order() -> void:
	var units: Array[Unit] = await _start([
		{"team": 0, "type": "Spearmen", "x": 600, "y": 300, "count": 64, "frontage": 16,
				"facing": [0, 1]},
		{"team": 0, "type": "Spearmen", "x": 600, "y": 480, "count": 64, "frontage": 16,
				"facing": [0, 1]}], true, 2103)
	var u: Unit = units[0]
	var friends: Unit = units[1]
	u.set_formation(Unit.FORMATION_LOOSE)
	for _t in range(1200):
		await get_tree().physics_frame
		if u._reform_bodies_settled():
			break
	assert_eq(_out_of_rank(u), 0, "precondition: the block stands in rank order")
	_battle.enqueue_order([u.uid], Vector2(600, 700), -1)
	var worst: int = 0
	var touched: bool = false
	var reach: float = 2.0 * u.soldier_body_radius() + 0.5
	for _t in range(900):
		await get_tree().physics_frame
		worst = maxi(worst, _out_of_rank(u))
		for p in u._sim_soldier_pos:
			for q in friends._sim_soldier_pos:
				if p.distance_to(q) <= reach:
					touched = true
	gut.p("halted short: out of rank %d, touched %s" % [worst, touched])
	assert_true(touched, "precondition: its men came up against the friends' bodies")
	assert_eq(worst, 0, "no man went past the man ahead of him in his file")


## No rock: an enemy block charges a friendly block that stands with a second block close behind
## it, and drives it back onto the men behind. Neither block's men go into each other or into
## the enemy's, and the men between are pressed with more than one man's strength.
func test_a_block_pressed_back_onto_its_comrades_keeps_every_body_apart() -> void:
	var units: Array[Unit] = await _start([
		{"team": 0, "type": "Spearmen", "x": 760, "y": 430, "count": 64, "frontage": 16,
				"facing": [0, 1]},
		{"team": 0, "type": "Spearmen", "x": 760, "y": 394, "count": 64, "frontage": 16,
				"facing": [0, 1]},
		{"team": 1, "type": "Spearmen", "x": 760, "y": 540, "count": 128, "frontage": 16,
				"facing": [0, -1]}], false, 20530)
	_battle.enqueue_stance([units[0].uid, units[1].uid], Unit.ORDER_HOLD)
	var seen: Dictionary = await _watch(units, 600)
	gut.p("crowd press: %s" % seen)
	var strength: float = SoldierPushBack.strength_of(units[0], units[0].combat_profile()["mass"])
	assert_lte(seen["overlap"], SLACK, "no body went into another")
	assert_gt(seen["pressed"], 2.0 * strength, "the men between were pressed past one man's push")
