extends GutTest
## Body contact in whole battles (PushBackUnits.resolve run by Battle's soldier tick): a block
## driven back against a hill's rock face, and a block pressed back onto the comrades standing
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


func _start(scenario: Array, drill: bool, seed_run: int,
		hills: Array[Dictionary] = []) -> Array[Unit]:
	Replay.forced_seed = seed_run
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = drill
	_battle.scenario = scenario
	_battle.terrain = _battle.TERRAIN + hills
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
			out["overlap"] = maxf(out["overlap"], PushBackOverlap.deepest_overlap(u, units))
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


## Rock behind: an enemy block charges a friendly block that stands with its back to the hill, and drives
## it against the face. The men there are pressed between the rock and the men ahead of them.
func test_a_block_driven_against_the_rock_face_keeps_every_body_apart() -> void:
	var units: Array[Unit] = await _start([
		{"team": 0, "type": "Spearmen", "x": 760, "y": 430, "count": 64, "frontage": 16,
				"facing": [0, 1]},
		{"team": 1, "type": "Spearmen", "x": 760, "y": 540, "count": 128, "frontage": 16,
				"facing": [0, -1]}], false, 20530,
			[{"rect": Rect2(640, 300, 240, 105), "type": "hill", "kind": "block"}])
	assert_true(PathField.active != null and PathField.active.has_block_terrain(),
			"precondition: the hill's rock is on the field")
	_battle.enqueue_stance([units[0].uid], Unit.ORDER_HOLD)
	var seen: Dictionary = await _watch(units, 600)
	gut.p("rock face: %s" % seen)
	assert_lte(seen["overlap"], SLACK, "no body went into another")
	assert_gt(seen["pressed"], 2.0 * PushBackUnits.strength_of(units[0], units[0].combat_profile()["mass"]),
			"the men against the rock were pressed past one man's push")
	assert_eq(seen["in_rock"], 0, "and none was pushed into the rock")


## A block marching through a wood: where the body step holds a man off a trunk his step still went
## into (StepRound.hold), the push-back reads the step he took before that hold (Unit._held_off),
## so his legs load the trunk though no man of the block goes into it. Every man so held who still
## stands on the trunk once contact is done, his step going on into its centre from there by more
## than the roundoff in where he stands (PushBackHold.trunk_into), is pressed. A man carried off
## its surface, or sliding past it so his step no longer goes into it, is not.
func test_a_man_held_off_a_trunk_in_his_own_step_loads_it() -> void:
	var units: Array[Unit] = await _start([{"team": 0, "type": "Spearmen", "x": 200, "y": 400,
			"count": 48, "frontage": 8, "facing": [1, 0]}], true, 0,
			[{"rect": Rect2(300, 100, 600, 600), "type": "forest", "kind": "slow", "speed": 1.0,
					"ground": "woods"}])
	var u: Unit = units[0]
	var r: float = u.soldier_body_radius()
	_battle.enqueue_order([u.uid], Vector2(1100, 400), -1)
	var held: int = 0   # men-ticks a man was held off a trunk his step goes on into
	var unpressed: int = 0   # and of those, the ones nothing pressed
	for _t in range(1800):
		await get_tree().physics_frame
		for i in range(mini(u._held_off.size(), u._sim_compression.size())):
			var p: Vector2 = u._sim_soldier_pos[i]
			var own: Vector2 = p - u._pos_at_step[i] - u._held_off[i]   # his step before the hold
			var roundoff: float = PushBackRoundoff.at(p)
			for b in GroundField.active.standing.near(p, r + roundoff + GroundField.active.standing.widest()):
				var centre := Vector2(b.x, b.y)
				if p.distance_to(centre) <= r + roundoff + b.z and own.dot((centre - p).normalized()) > roundoff:
					held += 1
					unpressed += 1 if u._sim_compression[i] == 0.0 else 0
					break
	gut.p("held off a trunk: %d men-ticks, %d of them unpressed" % [held, unpressed])
	assert_gt(held, 0, "precondition: the trunks held men off steps going into them")
	assert_eq(unpressed, 0, "every man held off a trunk loads it")


## Rank order within each file, read off where the men stand (`positions`, with each man's file
## `files` and rank `ranks`, index-aligned) along the block's front `front`: how many men are not
## behind the man one rank before them in their own file. A man is behind him while his centre is
## behind that man's back, a body radius `r` behind his centre; a man who has come up level with
## him, beside him or past him is not.
func _out_of_rank(positions: PackedVector2Array, files: PackedInt32Array,
		ranks: PackedInt32Array, front: Vector2, r: float) -> int:
	var at := {}   # [file, rank] -> man
	for i in range(positions.size()):
		at[Vector2i(files[i], ranks[i])] = i
	var out: int = 0
	for key: Vector2i in at:
		var ahead: Vector2i = key - Vector2i(0, 1)
		if at.has(ahead) and (positions[at[key]] - positions[at[ahead]]).dot(front) > -r:
			out += 1
	return out


## The count _out_of_rank gives for `u` as its men stand: every man must have a file and a rank
## (Unit.soldier_ranks reads the dealt rank, or his depth in array order where none is stored).
func _unit_out_of_rank(u: Unit) -> int:
	var n: int = u._sim_soldier_pos.size()
	assert_eq(u._sim_soldier_file.size(), n, "every man has a file")
	return _out_of_rank(u._sim_soldier_pos, u._sim_soldier_file.slice(0, n), u.soldier_ranks(n),
			u.facing.normalized(), u.soldier_body_radius())


## The measure itself (the positive control): a file of three in order counts nothing; the man at
## the rear come up level with the man ahead of him, or past him, counts once.
func test_out_of_rank_counts_a_man_level_with_or_past_the_man_ahead() -> void:
	var files := PackedInt32Array([0, 0, 0])
	var ranks := PackedInt32Array([0, 1, 2])
	var front := Vector2(0, 1)
	var in_order := PackedVector2Array([Vector2(0, 20), Vector2(0, 11), Vector2(0, 2)])
	assert_eq(_out_of_rank(in_order, files, ranks, front, 4.5), 0, "a file in order")
	var level := PackedVector2Array([Vector2(0, 20), Vector2(0, 11), Vector2(9, 11)])
	assert_eq(_out_of_rank(level, files, ranks, front, 4.5), 1, "the rear man beside his leader")
	var past := PackedVector2Array([Vector2(0, 20), Vector2(0, 11), Vector2(0, 30)])
	assert_eq(_out_of_rank(past, files, ranks, front, 4.5), 1, "the rear man past both")


## A block marching in open order halts short of a friendly block standing across its way. Its order
## names them, so its guide goes by it alone and is not led round them (FriendsGround.standing). Its
## front rank stops short of the friends' bodies and the ranks behind come up on them; no man comes
## up level with or past the man ahead of him in his file, so rank order holds in every file on
## every tick. The block halted short: its order is not done, none of its men went past the
## friends, and its front rank stands at rest over the last STILL_TICKS. This guards the battle
## outcome only: it measured out of rank 0 with PushBackLanes._keeps_behind disabled as well, so
## it does not pin that rule; the keep-behind exception itself is pinned by
## test_soldier_push_back.gd's test_a_walker_stopped_short_behind_his_file_leader_waits_on_him.
func test_a_block_in_open_order_halted_short_keeps_rank_order() -> void:
	const STILL_TICKS := 60
	const MARCH_TICKS := 1800
	var units: Array[Unit] = await _start([
		{"team": 0, "type": "Spearmen", "x": 600, "y": 150, "count": 64, "frontage": 8,
				"facing": [0, 1]},
		{"team": 0, "type": "Spearmen", "x": 600, "y": 480, "count": 96, "frontage": 48,
				"facing": [0, 1]}], true, 2103)
	var u: Unit = units[0]
	var friends: Unit = units[1]
	u.set_formation(Unit.FORMATION_LOOSE)
	for _t in range(1200):
		await get_tree().physics_frame
		if u._reform_bodies_settled():
			break
	assert_eq(_unit_out_of_rank(u), 0, "precondition: the block stands in rank order")
	var dest := Vector2(u.position.x, 700)   # straight ahead of where it stands opened out
	_battle.enqueue_order([u.uid], dest, -1)
	u.current_order.target_uid = friends.uid
	var worst: int = 0
	var touched: bool = false
	var reach: float = 2.0 * u.soldier_body_radius() + 0.5
	var late := PackedVector2Array()
	for t in range(MARCH_TICKS):
		if t == MARCH_TICKS - STILL_TICKS:
			late = u._sim_soldier_pos.duplicate()
		await get_tree().physics_frame
		worst = maxi(worst, _unit_out_of_rank(u))
		for p in u._sim_soldier_pos:
			for q in friends._sim_soldier_pos:
				if p.distance_to(q) <= reach:
					touched = true
	var ranks: PackedInt32Array = u.soldier_ranks(u.soldiers)
	var front_moved: float = 0.0
	var deepest: float = -INF
	for i in range(u.soldiers):
		deepest = maxf(deepest, u._sim_soldier_pos[i].y)
		if ranks[i] == 0:
			front_moved = maxf(front_moved, u._sim_soldier_pos[i].distance_to(late[i]))
	var friends_rear: float = INF
	for q in friends._sim_soldier_pos:
		friends_rear = minf(friends_rear, q.y)
	var still: float = SoldierBodies.REST_SPEED * STILL_TICKS / float(Engine.physics_ticks_per_second)
	gut.p("halted short: out of rank %d, touched %s, front moved %.3f (rest %.3f), deepest %.1f, "
			% [worst, touched, front_moved, still, deepest] + "friends' rear %.1f" % friends_rear)
	assert_true(touched, "precondition: its men came up against the friends' bodies")
	assert_true(u.has_move_target, "precondition: its order is cut short, not done")
	assert_lt(deepest, friends_rear, "precondition: none of its men went past the friends")
	assert_lte(front_moved, still, "precondition: its front rank stands halted")
	assert_eq(worst, 0, "no man came up level with or past the man ahead of him in his file")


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
	var strength: float = PushBackUnits.strength_of(units[0], units[0].combat_profile()["mass"])
	assert_lte(seen["overlap"], SLACK, "no body went into another")
	assert_gt(seen["pressed"], 2.0 * strength, "the men between were pressed past one man's push")
