extends GutTest
## Armies on the march between provinces, when the campaign runs in real time: how fast they go, whom
## they meet, what comes of it, and what the computer's factions do in the meantime.

const State = preload("res://scripts/campaign/CampaignState.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")
const MarchesEnd = preload("res://scripts/campaign/MarchesEnd.gd")
const MarchNews = preload("res://scripts/campaign/MarchNews.gd")
const RealTime = preload("res://scripts/campaign/RealTime.gd")

const US := 0
const FOE := 1
const ROAD_M := 110000.0   # five days on foot


## Provinces in a row, 0 up, each [owner, regiments].
func _row(held: Array, peace: Array = []) -> State:
	var list: Array = []
	for id: int in held.size():
		list.append({"id": id, "name": "P%d" % id, "owner": held[id][0], "regiments": held[id][1],
				"adj": [id - 1, id + 1].filter(func(n: int) -> bool: return n >= 0 and n < held.size())})
	return State.new({"faction_names": ["Us", "Foe"], "provinces": list, "peace": peace}, 1)


func _foot(n: int) -> Array:
	return Army.raise(n, ["Infantry"])


func _settle_next(state: State, leads: int = US) -> Dictionary:
	return MarchesEnd.settle(state, Marches.next_due(state, leads))


func test_an_army_goes_at_the_pace_of_its_slowest_regiment() -> void:
	assert_eq(Marches.metres_a_day([Army.regiment("Cavalry")]), 40000.0)
	assert_eq(Marches.metres_a_day([Army.regiment("Cavalry"), Army.regiment("Infantry")]), 22000.0)


func test_an_army_joins_its_own_side_after_the_days_that_its_road_takes() -> void:
	var state := _row([[US, _foot(2)], [US, _foot(1)]])
	var column: Dictionary = Marches.set_out(state, 0, 1, ROAD_M)
	assert_eq(state.army_of(0), 0, "it has left")
	assert_eq(MarchNews.days_left(column), 5)
	Marches.step(state, 4.9)
	assert_eq(Marches.next_due(state), {}, "still on its way")
	Marches.step(state, 0.2)
	var result: Dictionary = _settle_next(state)
	assert_true(result["reinforced"])
	assert_eq(state.army_of(1), 3)
	assert_eq(state.marches, [])
	assert_eq(MarchNews.came_of_it(state, result, US), "Your army has joined the others in P1.")


func test_an_army_takes_a_province_that_nobody_holds() -> void:
	var state := _row([[US, _foot(2)], [FOE, []], [FOE, _foot(1)]])
	Marches.set_out(state, 0, 1, ROAD_M)
	Marches.step(state, 6.0)
	var result: Dictionary = _settle_next(state)
	assert_eq(state.owner_of(1), US)
	assert_eq(state.army_of(1), 2)
	assert_eq(MarchNews.came_of_it(state, result, US), "Your army holds P1, which nobody defended.")
	assert_eq(MarchNews.came_of_it(state, result, FOE), "Us marched into P1, which nobody defended.")


func test_beaten_defenders_fall_back_and_beaten_attackers_go_home() -> void:
	var state := _row([[US, _foot(6)], [FOE, _foot(2)], [FOE, []]])
	var column: Dictionary = Marches.set_out(state, 0, 1, ROAD_M)
	Marches.step(state, 6.0)
	var due: Dictionary = Marches.next_due(state, US)
	assert_true(MarchesEnd.is_a_fight(state, due))
	var lost: Dictionary = MarchesEnd.fought(state, due, {"attacker_won": false, "attacker": _foot(3),
			"defender": _foot(1), "seconds": 60.0})
	assert_eq([column["from"], column["to"], column["gone_m"]], [1, 0, 0.0], "it goes back the whole way")
	assert_eq(MarchNews.came_of_it(state, lost, US),
			"Your army lost to Foe at P1 with 360 men left; it falls back to P0.")
	Marches.turn_about(column)
	assert_eq(column["gone_m"], ROAD_M)
	var won: Dictionary = MarchesEnd.fought(state, Marches.next_due(state, US), {"attacker_won": true,
			"attacker": _foot(2), "defender": _foot(1), "seconds": 60.0})
	assert_eq(state.owner_of(1), US)
	assert_eq(state.army_of(2), 1, "the beaten are in the next province of their own")
	assert_eq(MarchNews.came_of_it(state, won, FOE),
			"Your army lost to Us at P1 with 120 men left; it falls back to P2.")


func test_two_armies_on_one_road_meet_where_they_are() -> void:
	var state := _row([[US, _foot(5)], [FOE, _foot(1)]])
	var ours: Dictionary = Marches.set_out(state, 0, 1, ROAD_M)
	Marches.step(state, 1.0)
	var theirs: Dictionary = Marches.set_out(state, 1, 0, ROAD_M)
	Marches.step(state, 1.9)
	assert_eq(Marches.next_due(state, US), {})
	Marches.step(state, 0.2)
	var due: Dictionary = Marches.next_due(state, US)
	assert_same(due["column"], ours)
	assert_same(due["foe"], theirs)
	assert_same(Marches.next_due(state, FOE)["column"], theirs, "the one who leads is named first")
	var result: Dictionary = MarchesEnd.settle(state, due)
	assert_true(result["attacker_won"], "five regiments against one")
	assert_true(ours["regiments"].size() > 0 and ours["to"] == 1, "the winners go on")
	assert_string_starts_with(MarchNews.came_of_it(state, result, US), "Your army beat Foe on the road to P1 with ")


func test_the_beaten_turn_back_on_the_road_or_are_gone() -> void:
	for left: int in [0, 1]:
		var state := _row([[US, _foot(5)], [FOE, _foot(2)]])
		Marches.set_out(state, 0, 1, ROAD_M)
		var theirs: Dictionary = Marches.set_out(state, 1, 0, ROAD_M)
		Marches.step(state, 2.6)
		var result: Dictionary = MarchesEnd.fought(state, Marches.next_due(state, US), {"attacker_won": true,
				"attacker": _foot(4), "defender": _foot(left)})
		if left == 0:
			assert_eq(state.marches.size(), 1)
			assert_string_ends_with(MarchNews.came_of_it(state, result, US), "they are destroyed.")
		else:
			assert_eq(theirs["to"], 1, "back to where it came from")
			assert_string_ends_with(MarchNews.came_of_it(state, result, US), "they fall back to P1.")


func test_an_army_turns_back_from_a_province_that_made_peace() -> void:
	var state := _row([[US, _foot(2)], [FOE, []]])
	var column: Dictionary = Marches.set_out(state, 0, 1, ROAD_M)
	state.make_peace(US, FOE)
	assert_false(Marches.may_set_out(state, 1, 0))
	Marches.step(state, 6.0)
	assert_eq(MarchNews.came_of_it(state, _settle_next(state), US), "Your army turns back from P1, where you are at peace.")
	assert_eq(column["to"], 0)


func test_an_army_with_no_country_behind_it_scatters_where_it_finds_peace() -> void:
	var state := _row([[US, _foot(2)], [FOE, []]])
	Marches.set_out(state, 0, 1, ROAD_M)
	state.provinces[0]["owner"] = FOE
	state.make_peace(US, FOE)
	Marches.step(state, 6.0)
	assert_eq(MarchNews.came_of_it(state, _settle_next(state), US),
			"Your army has no country left to go back to, and scatters at P1.")
	assert_eq(state.marches, [])


func test_the_player_hears_nothing_of_marches_that_are_not_his() -> void:
	var state := _row([[FOE, _foot(2)], [FOE, []]])
	Marches.set_out(state, 0, 1, ROAD_M)
	Marches.step(state, 6.0)
	assert_eq(MarchNews.came_of_it(state, _settle_next(state), US), "")


func _real_time() -> RealTime:
	return RealTime.new(24, func(_from: int, _to: int) -> float: return ROAD_M)


func test_the_computers_army_marches_on_its_own_day_and_ours_waits_for_orders() -> void:
	var state := _row([[US, _foot(1)], [FOE, _foot(6)]])
	var clock := _real_time()
	for tick in range(1, 24):
		clock.step(state, tick, US)
	assert_eq(state.marches, [])
	clock.step(state, 24, US)
	assert_eq(state.marches.map(func(c: Dictionary) -> int: return c["faction"]), [FOE])


func test_an_army_waits_for_a_foe_who_is_coming_to_it() -> void:
	var state := _row([[US, _foot(1)], [FOE, _foot(6)], [US, _foot(1)]])
	var clock := _real_time()
	clock.send(state, 0, 1)
	for tick in range(1, 49):
		clock.step(state, tick, US)
	assert_eq(state.army_of(1), 6)


func test_a_round_of_days_brings_what_the_end_of_a_turn_does() -> void:
	var tired: Array = [Army.regiment("Infantry", 60, 50.0)]
	var state := _row([[US, tired], [FOE, _foot(1)]], [[US, FOE, 2]])
	var men := 0
	for tick in range(1, 241):
		men += int(_real_time().step(state, tick, US)["men"])
	assert_gt(men, 0, "new men have joined")
	assert_gt(float(state.regiments_of(0)[0]["morale"]), 50.0)
	assert_eq(state.truce_remaining(US, FOE), 1)
	assert_eq(state.turn, 2)


func test_a_battle_fought_out_brings_the_armies_on_the_march_back() -> void:
	var state := _row([[US, _foot(2)], [FOE, _foot(1)]])
	Marches.set_out(state, 0, 1, ROAD_M)
	Marches.step(state, 1.0)
	var back := _row([[US, []], [FOE, []]])
	back.restore(state.snapshot())
	assert_eq(back.marches, state.marches)
	assert_almost_eq(back.faction_strength(US), 2.0, 0.01, "an army on the march counts for its side")


func test_an_army_on_the_march_sees_both_ends_of_its_road() -> void:
	var state := _row([[US, _foot(1)], [FOE, _foot(1)], [FOE, _foot(1)]])
	Marches.set_out(state, 0, 1, ROAD_M)
	assert_eq(state.sight.of(state, US, 1)["army"], 1)
	assert_eq(state.sight.of(state, US, 2)["army"], 0)


func test_the_same_orders_make_the_same_war() -> void:
	assert_eq(_sixty_days(), _sixty_days())


func _sixty_days() -> Dictionary:
	var state := _row([[US, _foot(3)], [US, _foot(2)], [FOE, _foot(2)], [FOE, _foot(4)]])
	for tick in range(1, 24 * 60):
		_real_time().step(state, tick, State.NO_WINNER)
		while not Marches.next_due(state).is_empty():
			_settle_next(state, State.NO_WINNER)
	return state.snapshot().merged({"quick_battle_figures": null}, true)
