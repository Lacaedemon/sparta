extends GutTest
## A block whose men keep on each other passes a gap or a ford narrower than its front (GuideGap,
## KeepersFallBack): its outer files fall back in their own lanes behind the middle ones, a leader who
## stays in front is guide, and beyond it the files come up again. At a ford it waits its turn.

const LEFT_ROCK := Rect2(250, 420, 280, 70)
const RIGHT_ROCK := Rect2(670, 420, 280, 70)
const FORD := {"rect": [0, 380, 1200, 180], "flow": "x", "depth_m": 1.6, "bank_rise_m": 0.2,
		"bank_run_m": 0.5, "shelf_m": 4.0, "fords": [{"from": 500, "to": 700, "depth_m": 0.6}]}

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _keeping(at: Vector2, men: int, files: int, facing: Vector2 = Vector2.DOWN) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men, "frontage": files,
			"facing": [facing.x, facing.y], "file_major_reform": true, "relational_keeping": true}


func _start(scenario: Array, rock: Array = [], rivers: Array = []) -> Array[Unit]:
	Replay.forced_seed = 2330
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = scenario
	_battle.rivers.assign(RiverMap.parse(rivers)["rivers"] if not rivers.is_empty() else [])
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


## The men of `u` now falling back who have left the lane they marched in (`lanes`, by man, across the
## front) by more than half a body while the last man of the file they go behind is not yet past them.
func _out_of_lane(u: Unit, lanes: PackedFloat32Array) -> int:
	var deep: Dictionary = {}
	for i in range(u.soldiers):
		if not u._sim_soldier_fell_back[i]:
			var f: int = u._sim_soldier_file[i]
			deep[f] = minf(deep.get(f, INF), u._sim_soldier_pos[i].y)
	var out: int = 0
	for i in range(u.soldiers):
		var p: Vector2 = u._sim_soldier_pos[i]
		if u._sim_soldier_fell_back[i] and absf(p.x - lanes[i]) > u.soldier_body_radius() \
				and p.y > deep[u._sim_soldier_file[i]]:
			out += 1
	return out


func test_a_block_goes_through_a_gap_narrower_than_its_front() -> void:
	var dest := Vector2(600, 800)
	var u: Unit = (await _start([_keeping(Vector2(600, 200), 96, 12)], [LEFT_ROCK, RIGHT_ROCK]))[0]
	var lanes := PackedFloat32Array()
	for p in u._sim_soldier_pos:
		lanes.append(p.x)
	_battle.enqueue_order([u.uid], dest, -1)
	var least: int = 12
	var strayed: int = 0
	var led_from_front: bool = true
	var on_rock: int = 0
	var jump: float = 0.0
	var early: int = 0
	var took: int = -1
	for t in range(2400):
		var was: Vector2 = u.position
		var files: int = u.formation_files(u.soldiers)
		await get_tree().physics_frame
		if u.formation_files(u.soldiers) == files:   # as they change, the block's middle is another man's place
			jump = maxf(jump, u.position.distance_to(was))
		on_rock = maxi(on_rock, Array(u._sim_soldier_pos).filter(func(p: Vector2) -> bool:
				return LEFT_ROCK.has_point(p) or RIGHT_ROCK.has_point(p)).size())
		least = mini(least, u.formation_files(u.soldiers))
		if not u._fronts_before.is_empty() and u._coming_up_from == 0:
			strayed = maxi(strayed, _out_of_lane(u, lanes))
			led_from_front = led_from_front and not u._sim_soldier_fell_back[SoldierKeepingGuide.guide_of(u)]
		elif u._coming_up_from > 0:
			early = maxi(early, Array(u._sim_soldier_pos).filter(func(p: Vector2) -> bool:
					return p.y < LEFT_ROCK.end.y).size())
		if not u.has_move_target and u.current_order == null and t > 100:
			took = t if took < 0 else took
			if t > took + 360:
				break
	gut.p("took %d, least %d, strayed %d, jump %.2f, early %d, at %s" % [took, least, strayed, jump, early,
			u.position])
	assert_gt(took, 0, "its march ends")
	assert_eq(least, 6, "it goes through on half its files")
	assert_eq(on_rock, 0, "no man goes on the rock")
	assert_eq(strayed, 0, "each man drops back in his own lane till the file he goes behind has passed him")
	assert_true(led_from_front, "a leader who stays in front is guide")
	assert_eq(early, 0, "no file comes up before the whole block is out of the gap")
	assert_lt(jump, 4.0, "the block's position does not leap as its men change places")   # tuned in wu, a walk is 0.43
	assert_eq(u.formation_files(u.soldiers), 12, "all its files are up again")
	assert_eq(SoldierKeepingGuide.guide_of(u), SoldierKeepingGuide.leads_from(u, true),
			"the leader of the right-hand file is guide again")
	assert_lt(u.position.distance_to(dest), 1.0, "on its mark")   # tuned in wu


func test_a_block_goes_over_a_ford_narrower_than_its_front_and_on_aslant() -> void:
	var dest := Vector2(520, 820)
	var u: Unit = (await _start([_keeping(Vector2(600, 180), 96, 12)], [], [FORD]))[0]
	_battle.enqueue_order([u.uid], dest, -1)
	var least: int = 12
	var took: int = -1
	for t in range(5600):   # wading at the pace of its slowest man
		await get_tree().physics_frame
		least = mini(least, u.formation_files(u.soldiers))
		if not u.has_move_target and u.current_order == null and t > 100:
			took = t
			break
	gut.p("took %d, least %d, at %s" % [took, least, u.position])
	assert_gt(took, 0, "its march ends")
	assert_eq(least, 6, "it goes over on half its files")
	for _t in range(1500):   # the last of its men still wade as its leader comes to his mark
		if u.formation_files(u.soldiers) == 12 and u.position.distance_to(dest) < 3.0:
			break
		await get_tree().physics_frame
	assert_eq(u.formation_files(u.soldiers), 12, "all its files are up again")
	assert_lt(u.position.distance_to(dest), 3.0, "on its mark")   # tuned in wu


func test_a_block_stands_till_its_turn_at_a_ford_comes() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(600, 280), 48, 8),
			_keeping(Vector2(690, 700), 32, 8, Vector2.UP)], [], [FORD])
	var first: Unit = units[0]
	var second: Unit = units[1]
	_battle.enqueue_order([first.uid], Vector2(330, 860), -1)
	while first.position.y < 285.0:   # he is on his way before the other steps off
		await get_tree().physics_frame
	_battle.enqueue_order([second.uid], Vector2(850, 130), -1)
	var waited: int = 0
	var moved: float = 0.0   # any way but straight back, to give the first room to come out
	var turned: float = 0.0
	for _t in range(5600):
		await get_tree().physics_frame
		if first.has_move_target and first.position.y < 500.0:
			waited += 1
			moved = maxf(moved, maxf(700.0 - second.position.y, absf(second.position.x - 690.0)))
			turned = maxf(turned, absf(second.facing.angle_to(Vector2.UP)))
		if waited > 0 and not first.has_move_target and not second.has_move_target:
			break
	gut.p("waited %d, moved %.1f, at %s and %s" % [waited, moved, first.position, second.position])
	assert_gt(waited, 300, "the first is long on its way over")
	assert_lt(moved, 2.0, "the other goes no nearer till then")   # tuned in wu
	assert_lt(turned, 0.02, "nor does it wheel")
	assert_lt(first.position.distance_to(Vector2(330, 860)), 3.0, "the first is on its mark")   # tuned in wu
	assert_lt(second.position.distance_to(Vector2(850, 130)), 3.0, "and so is the other")   # tuned in wu


## Beyond the gap stands rock right across, so a column has no room to wheel as it comes out; there is no
## other way, so its guide takes this one.
func test_with_no_other_way_he_takes_a_gap_with_little_room_beyond() -> void:
	var u: Unit = (await _start([_keeping(Vector2(600, 200), 96, 12)], [Rect2(-3000, 420, 3530, 70),
			Rect2(670, 420, 3000, 70), Rect2(450, 705, 3000, 70)]))[0]
	u.move_target = Vector2(300, 1000)
	var way: PackedVector2Array = GuideGap.look(u, u.position)
	assert_eq(GuideGap.files(u), 6, "on half its files")
	assert_gt(way.size(), 1, "by a turn")
	assert_eq(way[-1], u.move_target, "on to its mark")
