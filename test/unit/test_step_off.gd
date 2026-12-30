extends GutTest
## A block that starts close up behind friends, with no room to turn where it stands, backs off with its
## front held before it goes round them or through a gap between them (StepOff).

const MARK := Vector2(707, 662)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## 45 archers at `at`, facing south to three blocks of friends that stand shoulder to shoulder but for a
## gap narrower than the archers' front. They march on the slot grid unless they `keep` on each other.
func _start(at: Vector2, keep: bool = false) -> Array[Unit]:
	Replay.forced_seed = 2180
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [[at, "Archers", 45], [Vector2(340, 500), "Infantry", 120],
			[Vector2(760, 500), "Infantry", 120], [Vector2(1180, 500), "Infantry", 120]].map(
			func(s: Array) -> Dictionary: return {"team": 0, "x": s[0].x, "y": s[0].y, "type": s[1],
					"count": s[2], "facing": [0, 1]})
	_battle.terrain = []   # open ground: no wood for a man to go round
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			child.relational_keeping = keep
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Send them from `at` to the mark beyond the gap and see that they back off first, at no more than a walk
## and with their front held. Then, unless that is all (`only_back`), that they get there within `ticks`,
## their files falling back and coming up once.
func _back_off_and_go(at: Vector2, ticks: int, only_back: bool = false) -> void:
	var units: Array[Unit] = await _start(at)
	var u: Unit = units[0]
	var front := Vector2.ZERO   # as it steps off
	_battle.enqueue_order([u.uid], MARK, -1)
	var took: int = ticks
	var backing: int = 0
	var fastest: float = 0.0
	var turned: float = 0.0
	var fronts: int = 0
	var files: int = u.formation_files(u.soldiers)
	for t in range(ticks):
		await get_tree().physics_frame
		if fronts == 0 and StepOff.on_leg(u):
			front = u.facing if backing == 0 else front
			backing += 1
			fastest = maxf(fastest, u._current_speed)
			turned = maxf(turned, absf(front.angle_to(u.facing)))
		if u.formation_files(u.soldiers) != files:
			files = u.formation_files(u.soldiers)
			fronts += 1
		if only_back and backing > 0 and not StepOff.on_leg(u):
			break
		if t > 10 and u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("from %s: %d ticks, %d backing off, %.1f wu/s, turned %.2f, %d changes of front, at %s" % [
			at, took, backing, fastest, turned, fronts, u.position])
	assert_gt(backing, 0, "it backed off")
	assert_lte(fastest, u.walk_speed + 0.01, "at a walk")
	assert_almost_eq(turned, 0.0, 0.01, "its front held")
	if only_back:
		return
	assert_lt(took, ticks, "its order ended")
	assert_lt(u.position.distance_to(MARK), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_lte(fronts, 2, "its files fell back and came up once")


func test_archers_close_behind_friends_back_off_before_they_turn() -> void:
	await _back_off_and_go(Vector2(700, 400), 1200, true)


## From here the way to the gap is aslant: they come up only once the wider front stands clear of the
## friends too, or they would have to fall back again at once.
func test_archers_who_backed_off_go_through_the_gap_and_come_up_once() -> void:
	await _back_off_and_go(Vector2(780, 400), 4000)


## Men who keep on each other: the outer files fall back where the block stands, and only then does their guide
## lead them off by the flank and round into the gap.
func test_archers_who_keep_on_each_other_go_through_the_gap_too() -> void:
	const TICKS := 4800
	var units: Array[Unit] = await _start(Vector2(780, 362), true)
	var u: Unit = units[0]
	var off: bool = false   # by the flank, with files still on the way to their places
	_battle.enqueue_order([u.uid], MARK, -1)
	var took: int = TICKS
	var fronts: int = 0
	var files: int = u.formation_files(u.soldiers)
	for t in range(TICKS):
		await get_tree().physics_frame
		off = off or u.guide_aside != 0.0 and u.couple_transit_active(u.soldiers) and u.guide_speed() > 0.0
		fronts += int(u.formation_files(u.soldiers) != files)
		files = u.formation_files(u.soldiers)
		if t > 10 and u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("keeping: %d ticks, %d changes of front, at %s" % [took, fronts, u.position])
	assert_lt(took, TICKS, "their order ended")
	assert_false(off, "their guide waited for the files that fell back")
	assert_lt(u.position.distance_to(MARK), 2.0 * u.soldier_body_radius(), "at their mark")
	assert_eq(fronts, 2, "their files fell back and came up once")


## Pure of any march: who steps off, and which way.
func test_a_block_steps_off_only_where_it_has_no_room_to_turn() -> void:
	var units: Array[Unit] = await _start(Vector2(700, 200))
	var u: Unit = units[0]   # facing south
	var east := Vector2(900, u.position.y)
	var found := {"points": PackedVector2Array([east, MARK]), "round": true}
	var ways := RouteRoundBoxes.new(60.0, 80.0, Rect2(0, 0, 2000, 2000))
	assert_eq(StepOff.first(u, MARK, ways, found), found, "nobody near: it turns where it stands")
	ways.add(Rect2(u.position + Vector2(-100, 50), Vector2(200, 50)), 0.0)
	assert_eq(StepOff.first(u, MARK, ways, found.merged({"round": false}, true))["points"], found["points"],
			"its way bends round nobody")
	var ahead := {"points": PackedVector2Array([u.position + Vector2(5, 300)]), "round": true}
	assert_eq(StepOff.first(u, MARK, ways, ahead), ahead, "its way lies ahead: it has no turn to make")
	var way: Dictionary = StepOff.first(u, MARK, ways, found)
	assert_eq(way["points"][0], way["off"], "friends close ahead: it steps off first")
	assert_almost_eq(way["off"].x, u.position.x, 0.01, "straight")
	assert_lt(way["off"].y, u.position.y, "back")
	assert_true(StepOff.has_room(way["off"], ways), "to where it has room to turn")
	ways.add(Rect2(u.position + Vector2(-100, -100), Vector2(200, 50)), 0.0)
	assert_eq(StepOff.first(u, MARK, ways, found), found, "shut in before and behind: it does as it can")
