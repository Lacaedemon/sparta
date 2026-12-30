extends GutTest
## PrebattleScreen -> Battle hand-off: the CustomMatchup static holder, the shared line-spacing
## helpers it reuses from Battle._spawn_line, and the scenario it builds for a configured
## custom matchup.

const BattleScript = preload("res://scripts/Battle.gd")
const CustomMatchupScript = preload("res://scripts/CustomMatchup.gd")
const FactionScript = preload("res://scripts/Faction.gd")


# CustomMatchup is a static holder (like PathField.active/Settings) -- its state persists
# across every test in this GUT run, not just within one test function. Save and restore it
# around every test that sets pending_team_0/1 so a later, unrelated test that loads
# Battle.tscn plain doesn't silently inherit a leftover custom matchup instead of spawning the
# default line.
var _saved_team_0: Array[String] = []
var _saved_team_1: Array[String] = []
var _saved_faction_0: int = FactionScript.NONE
var _saved_faction_1: int = FactionScript.NONE


func before_each() -> void:
	_saved_team_0 = CustomMatchupScript.pending_team_0
	_saved_team_1 = CustomMatchupScript.pending_team_1
	_saved_faction_0 = CustomMatchupScript.pending_faction_0
	_saved_faction_1 = CustomMatchupScript.pending_faction_1


func after_each() -> void:
	CustomMatchupScript.pending_team_0 = _saved_team_0
	CustomMatchupScript.pending_team_1 = _saved_team_1
	CustomMatchupScript.pending_faction_0 = _saved_faction_0
	CustomMatchupScript.pending_faction_1 = _saved_faction_1


# --- CustomMatchup.pending() / clear() ---------------------------------------

func test_pending_is_false_with_no_rosters_set() -> void:
	CustomMatchupScript.clear()
	assert_false(CustomMatchupScript.pending())


func test_pending_is_true_with_only_team_0_set() -> void:
	CustomMatchupScript.clear()
	CustomMatchupScript.pending_team_0 = ["Spartan Hoplites"]
	assert_true(CustomMatchupScript.pending())


func test_clear_empties_both_rosters() -> void:
	CustomMatchupScript.pending_team_0 = ["Spartan Hoplites"]
	CustomMatchupScript.pending_team_1 = ["Hastati"]
	CustomMatchupScript.clear()
	assert_true(CustomMatchupScript.pending_team_0.is_empty())
	assert_true(CustomMatchupScript.pending_team_1.is_empty())
	assert_false(CustomMatchupScript.pending())


func test_clear_forgets_both_factions_too() -> void:
	# A leftover faction would retitle a later standalone battle's HUD captions in a language
	# nobody picked, so clear() has to reach the factions as well as the rosters.
	CustomMatchupScript.pending_faction_0 = FactionScript.Type.SPARTA
	CustomMatchupScript.pending_faction_1 = FactionScript.Type.ROME
	CustomMatchupScript.clear()
	assert_eq(CustomMatchupScript.pending_faction_0, FactionScript.NONE)
	assert_eq(CustomMatchupScript.pending_faction_1, FactionScript.NONE)


func test_a_faction_alone_is_not_a_pending_matchup() -> void:
	# pending() stays keyed on the rosters: a faction with no units behind it is not a battle,
	# and reading it as one would replace the default line spawn with an empty scenario.
	CustomMatchupScript.clear()
	CustomMatchupScript.pending_faction_0 = FactionScript.Type.MACEDON
	assert_false(CustomMatchupScript.pending())


# --- _line_x_offsets (pure, shared with _spawn_line) -------------------------

func test_line_x_offsets_is_empty_for_no_units() -> void:
	var b := BattleScript.new()
	autofree(b)
	assert_eq(b._line_x_offsets([], 1600.0), [])


func test_line_x_offsets_first_offset_is_always_zero() -> void:
	var b := BattleScript.new()
	autofree(b)
	var xs: Array[float] = b._line_x_offsets([20.0, 20.0, 20.0], 1600.0)
	assert_almost_eq(xs[0], 0.0, 0.0001)
	assert_eq(xs.size(), 3)


func test_line_x_offsets_spaces_wider_units_further_apart_than_narrow_ones() -> void:
	var b := BattleScript.new()
	autofree(b)
	var narrow: Array[float] = b._line_x_offsets([10.0, 10.0], 1600.0)
	var wide: Array[float] = b._line_x_offsets([100.0, 100.0], 1600.0)
	assert_gt(wide[1] - wide[0], narrow[1] - narrow[0],
		"two wide blocks need a bigger gap than two narrow ones to stay non-overlapping")


func test_line_x_offsets_shrinks_gaps_to_fit_a_narrow_field() -> void:
	var b := BattleScript.new()
	autofree(b)
	# Half-widths chosen so the raw no-overlap total clearly overflows a tiny field.
	var xs: Array[float] = b._line_x_offsets([500.0, 500.0, 500.0], 300.0)
	assert_lt(xs[xs.size() - 1], 3000.0,
		"the total line width is shrunk to fit the field budget, not left at the raw no-overlap sum")


func test_line_x_offsets_counts_outer_half_widths_in_the_fit_budget() -> void:
	# Centre-span-only shrink used to leave the first/last blocks hanging past FIELD
	# once Normal/Loose widened those blocks. Three 400-wu-half units on a 1600 field
	# overflow on footprint even if the centre span alone could be forced into 1400.
	var b := BattleScript.new()
	autofree(b)
	var halves: Array[float] = [400.0, 400.0, 400.0]
	var field_width := 1600.0
	var xs: Array[float] = b._line_x_offsets(halves, field_width)
	var start_x: float = b._line_start_x(halves, xs, field_width)
	var left: float = start_x - halves[0]
	var right: float = start_x + xs[xs.size() - 1] + halves[halves.size() - 1]
	assert_gte(left, 0.0, "leftmost block stays on the field (left edge %.1f)" % left)
	assert_lte(right, field_width, "rightmost block stays on the field (right edge %.1f)" % right)


func test_line_x_offsets_closes_up_before_blocks_overlap() -> void:
	# Two wide blocks and eight worn ones fit side by side, but not 150 wu apart.
	var b := BattleScript.new()
	autofree(b)
	var halves: Array[float] = [300.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 300.0]
	var xs: Array[float] = b._line_x_offsets(halves, 1600.0)
	for i in range(1, halves.size()):
		assert_gte(xs[i] - xs[i - 1], halves[i] + halves[i - 1], "blocks %d and %d" % [i - 1, i])


# --- _custom_matchup_scenario -------------------------------------------------

func test_custom_matchup_scenario_resolves_roster_names_to_real_spawnable_types() -> void:
	var b := BattleScript.new()
	autofree(b)
	var specs: Array = b._custom_matchup_scenario(["Spartan Hoplites"], ["Equites Cavalry"])
	assert_eq(specs.size(), 2)
	var by_team: Dictionary = {}
	for spec in specs:
		by_team[int(spec["team"])] = spec
	assert_eq(str(by_team[0]["type"]), FactionScript.get_unit_type("Spartan Hoplites"))
	assert_eq(str(by_team[1]["type"]), FactionScript.get_unit_type("Equites Cavalry"))
	assert_eq(str(by_team[0]["type"]), "Spearmen")
	assert_eq(str(by_team[1]["type"]), "Cavalry")


func test_custom_matchup_scenario_assigns_correct_team_and_facing() -> void:
	var b := BattleScript.new()
	autofree(b)
	var specs: Array = b._custom_matchup_scenario(["Hastati"], ["Hastati"])
	var by_team: Dictionary = {}
	for spec in specs:
		by_team[int(spec["team"])] = spec
	assert_eq(by_team[0]["facing"], [0.0, 1.0], "team 0 faces down toward the enemy half")
	assert_eq(by_team[1]["facing"], [0.0, -1.0], "team 1 faces up toward the enemy half")
	assert_almost_eq(float(by_team[0]["y"]), float(b.spawn_line_ys[0]), 0.0001)
	assert_almost_eq(float(by_team[1]["y"]), float(b.spawn_line_ys[1]), 0.0001)
	assert_true(bool(by_team[0].get("front_on_line", false)), "a roster lines up front-on-line")
	assert_true(bool(by_team[1].get("front_on_line", false)), "a roster lines up front-on-line")


func test_custom_matchup_scenario_skips_an_unrecognized_roster_name() -> void:
	var b := BattleScript.new()
	autofree(b)
	var specs: Array = b._custom_matchup_scenario(["Not A Real Unit"], [])
	assert_eq(specs.size(), 0, "an unrecognized roster name is skipped, not spawned with no stats")


func test_custom_matchup_scenario_lines_up_multiple_units_without_collapsing_to_one_point() -> void:
	var b := BattleScript.new()
	autofree(b)
	var specs: Array = b._custom_matchup_scenario(
		["Spartan Hoplites", "Skiritai", "Hippeis Cavalry"], [])
	assert_eq(specs.size(), 3)
	var xs: Array[float] = []
	for spec in specs:
		xs.append(float(spec["x"]))
	assert_ne(xs[0], xs[1], "distinct units land at distinct x positions")
	assert_ne(xs[1], xs[2], "distinct units land at distinct x positions")


# --- Full spawn integration: Battle._ready() reads a pending custom matchup -----

func test_battle_spawns_a_pending_custom_matchup_instead_of_the_default_line() -> void:
	CustomMatchupScript.pending_team_0 = ["Hippeis Cavalry"]
	CustomMatchupScript.pending_team_1 = ["Balearic Slingers"]
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	await get_tree().physics_frame   # one tick to let _ready()'s spawn run

	var team_0_types: Array[String] = []
	var team_1_types: Array[String] = []
	for u in get_tree().get_nodes_in_group("units"):
		var unit: Unit = u as Unit
		if unit == null:
			continue
		var type_name: String = unit.unit_name.split(" ")[0]
		if unit.team == 0:
			team_0_types.append(type_name)
		else:
			team_1_types.append(type_name)

	assert_eq(team_0_types, ["Cavalry"], "team 0 spawns exactly the configured Hippeis Cavalry, as Cavalry")
	assert_eq(team_1_types, ["Archers"], "team 1 spawns exactly the configured Balearic Slingers, as Archers")


func test_battle_carries_the_pending_factions_through_to_the_hud() -> void:
	# The whole hand-off in one shot: the prebattle screen's faction choice survives the scene
	# swap (CustomMatchup), lands on the battle (Battle.team_factions), and reaches the HUD --
	# which is what makes a Spartan regiment's formation read "pyknosis" rather than a bare
	# interval. HUD.faction_for_team is the readout the captions themselves go through.
	CustomMatchupScript.pending_team_0 = ["Spartan Hoplites"]
	CustomMatchupScript.pending_team_1 = ["Hastati"]
	CustomMatchupScript.pending_faction_0 = FactionScript.Type.SPARTA
	CustomMatchupScript.pending_faction_1 = FactionScript.Type.ROME
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	await get_tree().physics_frame

	assert_eq(battle.team_factions, [FactionScript.Type.SPARTA, FactionScript.Type.ROME])
	var hud: Node = battle.get_node("HUD")
	assert_eq(hud.faction_for_team(0), FactionScript.Type.SPARTA)
	assert_eq(hud.faction_for_team(1), FactionScript.Type.ROME)


func test_a_battle_with_no_pending_matchup_keeps_both_sides_factionless() -> void:
	CustomMatchupScript.clear()
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	await get_tree().physics_frame

	assert_eq(battle.team_factions, [FactionScript.NONE, FactionScript.NONE])
	var hud: Node = battle.get_node("HUD")
	assert_eq(hud.faction_for_team(0), FactionScript.NONE,
			"a standalone battle reads exactly as it did before factions existed")


func test_a_staged_faction_survives_a_pending_matchup() -> void:
	# A demo/test stages team_factions before the battle enters the tree, so the value it
	# staged is the one the HUD must render -- the prebattle screen's own choice only fills
	# in the untouched Faction.NONE default, and never stamps over a deliberate stage.
	CustomMatchupScript.pending_team_0 = ["Spartan Hoplites"]
	CustomMatchupScript.pending_team_1 = ["Hastati"]
	CustomMatchupScript.pending_faction_0 = FactionScript.Type.SPARTA
	CustomMatchupScript.pending_faction_1 = FactionScript.Type.ROME
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	# Battle.team_factions is Array[int], so the staged pair has to be typed to assign.
	var staged: Array[int] = [FactionScript.Type.CARTHAGE, FactionScript.Type.MACEDON]
	battle.team_factions = staged
	add_child_autofree(battle)
	await get_tree().physics_frame

	assert_eq(battle.team_factions, staged,
			"the staged pair wins over the prebattle choice")
	var hud: Node = battle.get_node("HUD")
	assert_eq(hud.faction_for_team(0), FactionScript.Type.CARTHAGE)
	assert_eq(hud.faction_for_team(1), FactionScript.Type.MACEDON)


func test_a_custom_matchup_block_dresses_its_front_rank_on_its_line() -> void:
	# A deep cavalry squadron centred on the line would reach half its depth toward the
	# enemy; the live block's front rank must stand on the line instead.
	CustomMatchupScript.pending_team_0 = ["Hippeis Cavalry"]
	CustomMatchupScript.pending_team_1 = ["Equites Cavalry"]
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	await get_tree().physics_frame
	var units: Array = get_tree().get_nodes_in_group("units")
	assert_eq(units.size(), 2, "one block per side")
	for node in units:
		var u: Unit = node as Unit
		var front: float = -INF
		for p in u.soldier_world_slots(u.soldiers):
			front = maxf(front, (p - u.position).dot(u.facing))
		assert_gt(front, 100.0, "a cavalry squadron is deep, so dressing moves it")
		var line_y: float = float(battle.spawn_line_ys[u.team])
		assert_almost_eq(u.position.y + u.facing.y * front, line_y, 0.01,
				"%s's front rank stands on its line" % u.unit_name)


# --- Armies too large for one line --------------------------------------------------------

func test_a_large_custom_army_deploys_in_lines_on_a_field_that_holds_it() -> void:
	var army: Array[String] = []
	for roster_name in ["Hastati", "Principes", "Triarii", "Velites"]:
		for _i in range(4):
			army.append(roster_name)
	CustomMatchupScript.pending_team_0 = army
	CustomMatchupScript.pending_team_1 = ["Spartan Hoplites"]
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	var lines: Dictionary = {}
	for node in get_tree().get_nodes_in_group("units"):
		var unit: Unit = node as Unit
		if unit.team == 0:
			lines[unit.line_index] = lines.get(unit.line_index, 0) + 1
			assert_true(battle.field.has_point(unit.position))
		else:
			assert_eq(unit.max_soldiers, 140)
			assert_eq(unit.subunit_size, 32, "the Spartans keep their own files")
	assert_eq(lines, {0: 6, 1: 5, 2: 5})
