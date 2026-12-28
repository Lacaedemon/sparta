extends GutTest
## A battle settled on the map (CampaignQuickBattle): the figures it goes by, and the rule itself.

const Quick = preload("res://scripts/campaign/CampaignQuickBattle.gd")
const Figures = preload("res://scripts/campaign/CampaignQuickBattleFigures.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const CoverageLength = preload("res://test/helpers/coverage_length.gd")

## The share of its men the first regiment and the second have left at the end, over four to six
## battles of each pair that were played out, as [least, most].
const PLAYED := [
	["Spearmen", "Infantry", [0.93, 0.96], [0.10, 0.15]],
	["Spearmen", "Archers", [0.97, 1.0], [0.13, 0.34]],
	["Spearmen", "Cavalry", [0.98, 1.0], [0.37, 0.48]],
	["Infantry", "Archers", [0.99, 1.0], [0.15, 0.35]],
	["Infantry", "Cavalry", [0.87, 0.93], [0.62, 0.79]],
	["Cavalry", "Archers", [0.97, 1.0], [0.01, 0.10]],
]


func _of(type: String, count: int = -1, morale: float = 100.0, training: float = -1.0) -> Array:
	return [Army.regiment(type, count, morale, training)]


func _share(army: Array, type: String) -> float:
	return Army.men(army) / float(Army.TYPES[type]["men"])


func test_every_type_has_its_figures_against_every_other() -> void:
	var f := Figures.new()
	for table: Dictionary in [f.fells, f.breaks_at, f.gets_away]:
		assert_eq(table.keys(), Army.TYPES.keys())
		for type: String in table:
			assert_eq(table[type].keys(), Army.TYPES.keys(), type)


func test_it_ends_as_the_same_battle_does_when_it_is_played_out() -> void:
	for p: Array in PLAYED:
		for attacks in [true, false]:
			var r: Dictionary = Quick.fight(_of(p[0]), _of(p[1])) if attacks else Quick.fight(_of(p[1]), _of(p[0]))
			var what: String = p[0] + " against " + p[1]
			assert_eq(r["attacker_won"], attacks, what)
			var left: Array = [r["attacker"], r["defender"]] if attacks else [r["defender"], r["attacker"]]
			assert_between(_share(left[0], p[0]), p[2][0] - 0.05, p[2][1] + 0.05, what + ": the victors left")
			assert_between(_share(left[1], p[1]), p[3][0] - 0.05, p[3][1] + 0.05, what + ": the beaten left")


func test_men_who_break_come_back_shaken_and_both_sides_learn() -> void:
	var r: Dictionary = Quick.fight(_of("Infantry"), _of("Spearmen", -1, 80.0), 1.0, 1.0, 0.5)
	assert_eq([r["attacker"][0]["morale"], r["defender"][0]["morale"]], [Unit.RALLY_MORALE, 80.0], "the victors keep theirs")
	assert_eq([r["attacker"][0]["training"], r["defender"][0]["training"]], [0.75, 0.875])


func test_training_morale_numbers_and_edge_each_tell() -> void:
	var even: Dictionary = Quick.fight(_of("Infantry"), _of("Infantry"))
	assert_false(even["attacker_won"], "of equals the defender keeps the ground")
	assert_eq(even["attacker"], even["defender"], "though they fare alike")
	assert_true(Quick.fight(_of("Infantry", -1, 100.0, 0.6), _of("Infantry"))["attacker_won"], "better trained")
	assert_true(Quick.fight(_of("Infantry"), _of("Infantry", -1, 30.0))["attacker_won"], "in better heart")
	assert_true(Quick.fight(_of("Infantry"), _of("Infantry", 100))["attacker_won"], "more men")
	assert_true(Quick.fight(_of("Infantry"), _of("Infantry"), 1.1)["attacker_won"], "an edge")
	assert_true(Quick.fight(_of("Infantry") + _of("Infantry"), _of("Infantry"))["attacker_won"], "two to one")


func test_a_regiment_that_has_beaten_its_foe_turns_on_the_next() -> void:
	var r: Dictionary = Quick.fight(_of("Spearmen") + _of("Archers"), _of("Infantry") + _of("Infantry"))
	assert_true(r["attacker_won"], "the spearmen beat first the one and then the other")
	assert_gt(r["seconds"], Quick.fight(_of("Spearmen"), _of("Infantry"))["seconds"], "which takes longer")
	assert_eq(r["attacker"][1]["morale"], Unit.RALLY_MORALE, "the archers had broken all the same")


## Regiments a side, and the least and most of its men that each side, the victor first, had left
## over three to six battles that were played out.
func test_an_army_gives_way_long_before_its_men_are_spent() -> void:
	for p: Array in [[5, 5, [0.58, 0.68], [0.46, 0.67]], [4, 4, [0.56, 0.74], [0.33, 0.53]], [5, 4, [0.61, 0.79], [0.28, 0.41]]]:
		var sides: Array = [Army.raise(p[0]), Army.raise(p[1])]
		var r: Dictionary = Quick.fight(sides[0], sides[1], 1.1)
		assert_true(r["attacker_won"], str(p))
		assert_between(Army.men(r["attacker"]) / float(Army.men(sides[0])), p[2][0] - 0.08, p[2][1] + 0.08, str(p))
		assert_between(Army.men(r["defender"]) / float(Army.men(sides[1])), p[3][0] - 0.08, p[3][1] + 0.08, str(p))


func test_a_side_that_wins_has_someone_left() -> void:
	for a in range(1, 6):
		for edge: float in [0.9, 1.0, 1.1, 1.2]:
			var r: Dictionary = Quick.fight(_of("Spearmen", a), _of("Spearmen", a), edge)
			assert_gt(Army.men(r["attacker"] if r["attacker_won"] else r["defender"]), 0, "%d men, edge %s" % [a, edge])
	assert_eq(Quick.fight([], _of("Cavalry"))["attacker_won"], false, "no men, no victory")


## Only the plain run judges this. Under coverage the counts of lines run are kept in the same
## memory, and grow and shrink by far more than a fight could leave.
func test_a_battle_leaves_nothing_behind_in_memory() -> void:
	Quick.fight(Army.raise(5), Army.raise(5))
	if CoverageLength.under_coverage():
		pass_test("judged in the plain run")
		return
	var before: int = OS.get_static_memory_usage()
	for i in 100:
		Quick.fight(Army.raise(5), Army.raise(5))
	assert_lt(OS.get_static_memory_usage() - before, 20000, "a fight used to leave 2 KB behind")


func test_the_regiments_fight_the_foe_across_from_them() -> void:
	var ours: Array = _of("Spearmen") + _of("Cavalry")
	var well: Dictionary = Quick.fight(ours, _of("Infantry") + _of("Archers"))
	var ill: Dictionary = Quick.fight(ours, _of("Archers") + _of("Infantry"))
	assert_gt(Army.men(well["attacker"]), Army.men(ill["attacker"]), "the order of the line matters")


func test_a_large_battle_is_settled_at_once() -> void:
	var start: int = Time.get_ticks_msec()
	Quick.fight(Army.raise(40), Army.raise(40))
	assert_lt(Time.get_ticks_msec() - start, 5000, "well under the five seconds it may take")
