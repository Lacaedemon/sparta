extends GutTest
## Which way the word comes to a unit when everybody who has it shouts it on to everybody in earshot
## (WordSpreads): the quickest, however many units it goes through.

const TICK_S := 1.0 / 60.0
const SHOUT := 400.0   # wu, 20 m
const GENERAL := Vector2(200.0, 690.0)


## Blocks of foot facing down the field, each [x, y, men, files], with no enemy and no order of their own.
func _units(specs: Array) -> Array:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.terrain = []
	battle.field = Rect2(0, 0, 2400, 1600)
	battle.scenario = specs.map(func(s: Array) -> Dictionary: return {"team": 0, "type": "Infantry",
			"x": s[0], "y": s[1], "count": s[2], "frontage": s[3], "facing": [0, 1]})
	battle.order_carriage = BattleMap.parse({"field": [2400, 1600], "terrain": [],
			"orders": {"carried_by": "word_along_line", "pass_down_s": 0.0}})["orders"]
	add_child_autofree(battle)
	return [0, 1, 2, 3].map(func(uid: int) -> Unit: return battle.unit_by_uid(uid)).filter(
			func(u: Unit) -> bool: return u != null)


## The seconds the word takes from the general to `goal`, and the units it goes through on its way.
func _follow(goal: Unit, units: Array) -> Array:
	var rules: Dictionary = units[0].get_parent().get_parent().order_carriage
	var bearer: Dictionary = OrderBearer.make(goal.uid, OrderCarriage.Reading.WORD_ALONG_LINE, GENERAL)
	var through: Array = []
	for i in range(3600):
		OrderBearer.step(bearer, goal, units, rules, TICK_S)
		if int(bearer["in"]) >= 0 and not through.has(bearer["in"]):
			through.append(bearer["in"])
		if float(bearer["wait"]) >= 0.0:
			return [i * TICK_S, through]
	return [INF, through]


## A long front beside three short blocks. By the front the word goes through one unit, and by the
## short blocks through two, but running along the front takes longer than the shouts over the gaps.
func test_the_word_comes_by_the_quickest_way_not_through_the_fewest_units() -> void:
	var units: Array = _units([[800, 560, 140, 70], [450, 760, 20, 5], [900, 760, 20, 5], [1350, 760, 20, 5]])
	await wait_physics_frames(2)
	var goal: Unit = units[3]
	assert_lte(WordAlongLine.gap_between(units[0], goal), SHOUT, "the long front could tell it")
	assert_eq(WordSpreads.first_told(GENERAL, null, goal, units, SHOUT), units[1], "told by way of the short blocks")
	var short_way: Array = _follow(goal, units)
	assert_eq(short_way[1], [1, 2, 3], "through each of them in turn")
	var long_way: Array = _follow(goal, [units[0], goal])
	assert_eq(long_way[1], [0, 3], "the long front passes it on where it is alone")
	assert_lt(float(short_way[0]), float(long_way[0]), "and it comes later that way")


func test_a_neighbour_in_earshot_is_told_at_once_and_one_out_of_it_through_others() -> void:
	var units: Array = _units([[450, 760, 20, 5], [900, 760, 20, 5], [1350, 760, 20, 5]])
	await wait_physics_frames(2)
	var at: Vector2 = units[0].position
	assert_eq(WordSpreads.first_told(at, units[0], units[1], units, SHOUT), units[1])
	assert_eq(WordSpreads.first_told(at, units[0], units[2], units, SHOUT), units[1])


func test_nobody_is_told_over_a_gap_wider_than_a_shout() -> void:
	var units: Array = _units([[450, 760, 20, 5], [1350, 760, 20, 5]])
	await wait_physics_frames(2)
	assert_null(WordSpreads.first_told(units[0].position, units[0], units[1], units, SHOUT))
