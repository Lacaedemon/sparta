extends GutTest
## A block whose men keep on each other goes round what stands in its way to its mark (GuideWay): its
## guide walks a way that leaves the block room past rock and standing friends, turn by turn, and the
## men follow him. Where friends stand on the mark, it halts short of them and its march ends.

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A block of `men`, `files` wide (0: its usual front), that keeps on its men, at `at`, facing south.
func _keeping(at: Vector2, men: int, files: int) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men, "frontage": files,
			"facing": [0, 1], "file_major_reform": true, "relational_keeping": true}


func _friend(at: Vector2, men: int = 60) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men, "facing": [0, 1]}


func _start(scenario: Array, rock: Array = [], draw: int = 2047) -> Array[Unit]:
	Replay.forced_seed = draw
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = scenario
	_battle.terrain = _battle.TERRAIN.filter(   # its hill, and no wood for a man to go round
			func(patch: Dictionary) -> bool: return patch["kind"] == "block")
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	for r: Rect2 in rock:
		PathField.active.block_rect(r)
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## The ground the men of `f` stand on, bodies and all.
func _ground(f: Unit) -> Rect2:
	var out := Rect2(f._sim_soldier_pos[0], Vector2.ZERO)
	for p in f._sim_soldier_pos:
		out = out.expand(p)
	return out.grow(f.soldier_body_radius())


## How far the farthest man of `u` stands off the place he keeps by the men beside and before him.
func _off(u: Unit) -> float:
	var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
	var guide: int = SoldierKeepingGuide.guide_of(u)
	var out: float = 0.0
	for i in range(u.soldiers):
		if i != guide:
			out = maxf(out, u._sim_soldier_pos[i].distance_to(places[i]))
	return out


## Sends `u` to `dest` and runs until its march ends or `ticks` have passed, then 120 more. "took" is
## the tick it ended (`ticks` if not), "most" the most of its men ever on one of `ground` at once,
## "off" the farthest any man was off the place he keeps, "legs" the most legs its guide's way had,
## "hurry" the fastest any man went as the guide went on from a turn, "kept" whether its men kept on
## each other throughout.
func _march(u: Unit, dest: Vector2, ticks: int, ground: Array) -> Dictionary:
	_battle.enqueue_order([u.uid], dest, -1)
	var out := {"took": ticks, "most": 0, "off": 0.0, "legs": 0, "hurry": 0.0, "kept": true}
	for t in range(ticks + 120):
		var legs: int = u.guide_way.size()
		var pace: float = 0.0
		for v in u._sim_body_vel:
			pace = maxf(pace, v.length())
		await get_tree().physics_frame
		if u.guide_way.size() < legs and u.has_move_target:
			out["hurry"] = maxf(out["hurry"], pace)
		out["legs"] = maxi(out["legs"], u.guide_way.size())
		for box: Rect2 in ground:
			out["most"] = maxi(out["most"], Array(u._sim_soldier_pos).filter(box.has_point).size())
		if t % 5 == 0:
			out["off"] = maxf(out["off"], _off(u))
		if u.has_move_target:
			out["kept"] = out["kept"] and u.keeps_relationally(u.soldiers)
		elif u.current_order == null:
			out["took"] = mini(out["took"], t)
			if t >= out["took"] + 120:
				break
	gut.p("march to %s: %s, at %s" % [dest, out, u.position])
	return out


## The leader of the right-hand file of `u`.
func _right_leader(u: Unit) -> int:
	return SoldierKeepingGuide.leads_from(u, true)


## Marches the first of `scenario` to `dest` past the rest and `rock`, and sees that it comes to stand
## on its mark within `ticks` in good order, by a way with turns, with no man on their ground.
func _goes_round(scenario: Array, rock: Array, dest: Vector2, ticks: int) -> void:
	var units: Array[Unit] = await _start(scenario, rock)
	var u: Unit = units[0]
	var ground: Array = rock.duplicate()
	for f in units.slice(1):
		ground.append(_ground(f))
	var m: Dictionary = await _march(u, dest, ticks, ground)
	assert_lt(m["took"], ticks, "its march ends")
	assert_lt(u.position.distance_to(dest), 0.45, "on its mark")
	assert_true(m["kept"], "the men keep on each other all the way")
	assert_eq(m["most"], 0, "no man treads on their ground")
	assert_lt(m["off"], 0.2 * u.file_pitch_wu(), "every man stays by the men he keeps on")
	assert_gt(m["legs"], 1, "the way has turns")
	assert_lte(m["hurry"], u.walk_speed * u.guide_goes_on_at, "the men are up before the guide goes on")


func test_the_block_goes_round_a_standing_friend() -> void:
	await _goes_round([_keeping(Vector2(600, 500), 48, 8), _friend(Vector2(640, 800), 120)], [],
			Vector2(600, 1100), 3300)


func test_the_block_goes_round_rock_and_friends_together() -> void:
	await _goes_round([_keeping(Vector2(600, 500), 48, 8), _friend(Vector2(700, 800))],
			[Rect2(400, 760, 190, 80)], Vector2(620, 1150), 4100)


func test_the_block_goes_through_a_deployment_in_two_lines() -> void:
	await _goes_round([_keeping(Vector2(700, 300), 60, 10), _friend(Vector2(480, 500)),
			_friend(Vector2(920, 500)), _friend(Vector2(745, 700)), _friend(Vector2(480, 760))], [],
			Vector2(700, 1000), 4800)


## The lane is wide enough for a block that has wheeled square onto it, and hardly for one that has not:
## its guide takes the longer way that leaves room for either.
func test_the_block_goes_through_a_lane_between_friends_without_brushing_them() -> void:
	await _goes_round([_keeping(Vector2(620, 520), 48, 8), _friend(Vector2(495, 700)),
			_friend(Vector2(905, 700))], [], Vector2(780, 1000), 2000)


## Rock from either side of the field to a gap `wide` across, about x = 600.
func _wall(wide: float) -> Array:
	return [Rect2(0, 760, 600 - wide * 0.5, 60), Rect2(600 + wide * 0.5, 760, 1000 - wide * 0.5, 60)]


## No way leaves room for the block whichever way it faces, so it goes by the gap its front fits.
func test_the_block_takes_a_gap_its_front_fits_where_there_is_no_wider_way() -> void:
	const TICKS := 2000
	var rock: Array = _wall(157.0)
	var units: Array[Unit] = await _start([_keeping(Vector2(640, 520), 48, 8)], rock)
	var m: Dictionary = await _march(units[0], Vector2(560, 1000), TICKS, rock)
	assert_lt(m["took"], TICKS, "its march ends")
	assert_lt(units[0].position.distance_to(Vector2(560, 1000)), 0.1, "on its mark")
	assert_eq(m["most"], 0, "no man treads on the rock")
	assert_lt(m["off"], 0.2 * units[0].file_pitch_wu(), "every man stays by the men he keeps on")


## Rock leaves no gap as wide as its front: he heads for it all the same, as any block's guide does.
func test_with_only_a_gap_narrower_than_its_front_the_guide_heads_for_it_all_the_same() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(640, 520), 48, 8)], _wall(100.0))
	var u: Unit = units[0]
	u.move_target = Vector2(560, 1000)
	var way: PackedVector2Array = GuideLooks.way(u, u.position)
	assert_gt(way.size(), 1, "by a turn")
	assert_between(way[0].x, 550.0, 650.0, "at the gap")
	assert_eq(way[-1], u.move_target, "and on to its mark")


## A block that first holds to dress its ranks is not turned on its places then: its guide wheels it.
func test_a_wide_block_that_dresses_first_still_wheels_behind_its_guide() -> void:
	await _goes_round([_keeping(Vector2(1180, 200), 120, 0)], [], Vector2(1000, 760), 2400)


func test_it_halts_short_of_friends_who_stand_on_its_mark() -> void:
	const TICKS := 1200
	var units: Array[Unit] = await _start([_keeping(Vector2(600, 500), 48, 8), _friend(Vector2(600, 900))])
	var theirs: Rect2 = _ground(units[1])
	var m: Dictionary = await _march(units[0], units[1].position, TICKS, [theirs])
	assert_lt(m["took"], TICKS, "its march ends")
	assert_eq(m["most"], 0, "no man goes in among them")
	assert_between(theirs.position.y - _ground(units[0]).end.y, 0.0, units[0].file_pitch_wu(),
			"it stands close up to them")


## The friend stands clear when the guide sets out, and is on his mark before he comes to it.
func test_friends_who_come_to_stand_on_its_mark_stop_it_too() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _start([_keeping(Vector2(600, 400), 48, 8), _friend(Vector2(760, 1000))])
	var mark := Vector2(600, 1000)
	_battle.enqueue_order([units[1].uid], mark, -1)
	var m: Dictionary = await _march(units[0], mark, TICKS, [])
	assert_lt(units[1].position.distance_to(mark), 5.0, "the friend stands on the mark")
	assert_lt(m["took"], TICKS, "its march ends")
	assert_lt(_ground(units[0]).end.y, _ground(units[1]).position.y + 1.0, "short of him")
	assert_lt(_off(units[0]), 1.0, "in good order")


## The friends' men stand in the way of the guide's last step, a little short of his halting point.
func test_men_who_let_the_guide_come_no_nearer_end_the_march() -> void:
	const TICKS := 1400
	var units: Array[Unit] = await _start([_keeping(Vector2(560, 500), 30, 8), _friend(Vector2(600, 900), 120)])
	var m: Dictionary = await _march(units[0], Vector2(680, 960), TICKS, [_ground(units[1])])
	assert_lt(m["took"], TICKS, "its march ends")
	assert_eq(m["most"], 0, "short of them")
	assert_lt(_off(units[0]), 1.0, "in good order")


## Friends stand close by the flank it would wheel on: it marches off by the flank, and wheels once clear.
func test_a_block_with_no_room_to_wheel_keeps_its_front_until_it_has() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _start([_keeping(Vector2(600, 500), 48, 8), _friend(Vector2(790, 500))])
	var u: Unit = units[0]
	var theirs: Rect2 = _ground(units[1])
	var from: float = theirs.position.x - _ground(u).end.x
	assert_between(from, 1.0, 60.0, "the friends stand close by")
	var dest := Vector2(300, 700)
	assert_false(WheelRoom.has(u, _right_leader(u), u.facing.angle_to(dest - u.position), dest), "no room at first")
	assert_true(WheelRoom.has(u, _right_leader(u), 0.0, dest), "standing by them is no hindrance")
	var m: Dictionary = await _march(u, dest, TICKS, [theirs])
	assert_lt(m["took"], TICKS, "its march ends")
	assert_eq(m["most"], 0, "no man swings into them")
	assert_lt(u.position.distance_to(dest), 0.45, "on its mark")
	assert_gt(u.facing.dot(Vector2(-300, 200).normalized()), 0.95, "its front on the way it went")

