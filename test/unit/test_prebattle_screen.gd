extends GutTest
## Custom battle prebattle unit selection screen tests.

const PrebattleScreenScript = preload("res://scripts/PrebattleScreen.gd")
const FactionScript = preload("res://scripts/Faction.gd")


func _screen() -> PrebattleScreen:
	var screen := PrebattleScreenScript.new()
	add_child_autofree(screen)
	return screen


func _pick_none(army: RosterColumn) -> void:
	for unit_name in FactionScript.get_roster(army.faction):
		army.set_count(unit_name, 0)


func test_each_side_starts_with_one_regiment_of_each_of_its_factions_units() -> void:
	var screen := _screen()
	assert_eq(screen.armies[0].faction, FactionScript.Type.SPARTA)
	assert_eq(screen.armies[1].faction, FactionScript.Type.ROME)
	for army in screen.armies:
		assert_eq(army.roster(), FactionScript.get_roster(army.faction))


func test_a_side_can_field_forty_regiments_and_more() -> void:
	var army: RosterColumn = _screen().armies[1]
	_pick_none(army)
	army.set_count("Hastati", 40)
	army.set_count("Velites", 2)
	var picked: Array[String] = army.roster()
	assert_eq(picked.size(), 42)
	assert_eq(picked.count("Hastati"), 40)
	assert_eq(picked.count("Velites"), 2)
	assert_eq(army._total.text, "42 regiments, 4980 men")


func test_the_total_reads_right_for_a_single_regiment() -> void:
	var army: RosterColumn = _screen().armies[1]
	_pick_none(army)
	army.set_count("Hastati", 1)
	assert_eq(army._total.text, "1 regiment, 120 men")


func test_picking_a_faction_takes_the_units_of_its_roster() -> void:
	var army: RosterColumn = _screen().armies[0]
	army.set_count("Skiritai", 9)
	army.pick_faction(FactionScript.Type.CARTHAGE)
	assert_eq(army.faction, FactionScript.Type.CARTHAGE)
	assert_eq(army.roster(), FactionScript.get_roster(FactionScript.Type.CARTHAGE))


func test_start_button_disables_when_a_roster_empties_and_reenables_when_refilled() -> void:
	# A battle with one side already empty ends on its very first tick (Battle._check_victory
	# sees that side never had anything in play) -- the Start button must not be pressable
	# in that state.
	var screen := _screen()
	assert_false(screen._start_btn.disabled, "both sides start with units, so Start is enabled")
	for army in screen.armies:
		_pick_none(army)
		assert_true(screen._start_btn.disabled, "Start disables once a side has no units")
		army.set_count(FactionScript.get_roster(army.faction)[0], 1)
		assert_false(screen._start_btn.disabled, "Start re-enables once it has one again")
