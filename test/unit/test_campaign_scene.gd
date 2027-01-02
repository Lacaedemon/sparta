extends GutTest
## Smoke test for the campaign scene: instantiates Campaign.tscn so _ready,
## the CampaignMap/CampaignHUD signal wiring, and a click→move→end-turn round all run
## without error. Complements test_campaign_state.gd (which covers the rules in
## isolation) by exercising the Node/scene layer.

const CampaignScene = preload("res://scenes/Campaign.tscn")
const CampaignLoader = preload("res://scripts/campaign/CampaignLoader.gd")
const Campaigns = preload("res://scripts/campaign/Campaigns.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")


# CampaignBattle is a process-wide static holder; clear it around every test so a
# campaign-launched battle set up in one test can't leak into another's scene
# load (where _ready would try to resume from it).
func before_each() -> void:
	CampaignBattle.clear()


func after_each() -> void:
	CampaignBattle.clear()


# A point guaranteed inside the polygon: the centroid of one triangle from its
# triangulation lies within that triangle, hence within the polygon. (The vertex
# average can fall outside a concave polygon.)
func _interior_point(poly: PackedVector2Array) -> Vector2:
	var tris := Geometry2D.triangulate_polygon(poly)
	if tris.size() >= 3:
		return (poly[tris[0]] + poly[tris[1]] + poly[tris[2]]) / 3.0
	var sum := Vector2.ZERO   # degenerate fallback
	for v in poly:
		sum += v
	return sum / poly.size()


# province id -> a point guaranteed inside its polygon.
func _centroids() -> Dictionary:
	var out := {}
	for p in CampaignLoader.load_map(Campaigns.DEFAULT_PATH)["provinces"]:
		out[int(p["id"])] = _interior_point(p["polygon"])
	return out


func _scene() -> Node:
	var s := CampaignScene.instantiate()
	add_child_autofree(s)   # runs _ready on CampaignMap + CampaignHUD
	# CampaignMap builds its state synchronously but defers the first HUD refresh
	# (its _ready runs before the sibling HUD's); let that deferred call run first.
	await get_tree().process_frame
	return s


func test_the_map_keeps_who_commands_in_battle() -> void:
	var s = await _scene()
	var toggle: CheckButton = s.get_node("CampaignHUD/GeneralLeads")
	assert_false(toggle.button_pressed, "the player commands until he says otherwise")
	toggle.button_pressed = true
	assert_true(CampaignBattle.general_leads)
	var back = await _scene()   # as on coming back from a battle
	assert_true(back.get_node("CampaignHUD/GeneralLeads").button_pressed)
	CampaignBattle.general_leads = false


func test_scene_comes_up() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_not_null(map._state, "campaign state is built on _ready")
	assert_eq(map._state.provinces.size(), 9, "the Gallic War map has 9 provinces")
	assert_eq(map._state.current_faction, 0, "Rome (player) moves first")
	assert_eq(map._selected, -1, "nothing selected initially")


func test_click_selects_then_orders() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var c := _centroids()

	# Use quick-resolve so a contested attack resolves on the map instead of launching
	# the tactical battle — this test exercises the move/attack order path.
	map._auto_resolve = true

	# Click a Roman, manned province (Narbonensis = id 0) -> it becomes selected.
	map._on_click(c[0])
	assert_eq(map._selected, 0, "clicking your own army selects it")

	# Click adjacent Gallic Helvetia (id 6) -> issues a move/attack, clears selection.
	var before_owner: int = map._state.owner_of(6)
	map._on_click(c[6])
	assert_eq(map._selected, -1, "issuing an order clears the selection")
	assert_eq(map._state.movable_provinces(0).has(0), false, "the ordered army has spent its move")
	# Either it was taken (owner flips) or the assault failed (still Gallic) -- both fine,
	# we only assert the order resolved without error.
	assert_true(map._state.owner_of(6) == 0 or map._state.owner_of(6) == before_owner,
			"the order resolved to a valid outcome")


func test_falls_back_to_default_when_selected_missing() -> void:
	# An unreadable selected campaign must fall back to the default, not crash.
	Campaigns.selected_path = "res://data/campaigns/__does_not_exist__.json"
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_eq(map._state.provinces.size(), 9, "fell back to the default Gallic War map")
	Campaigns.selected_path = Campaigns.DEFAULT_PATH   # restore for other tests


func test_restart_re_enables_end_turn() -> void:
	# Regression: show_victory disables End Turn; restarting must re-enable it and
	# clear the end overlay, or "New Campaign" leaves an unplayable board.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	hud.show_victory("test")
	assert_true(hud._end_turn_button.disabled, "End Turn is disabled at game over")
	map._restart()
	assert_false(hud._end_turn_button.disabled, "restarting re-enables End Turn")
	assert_false(hud._overlay.visible, "and hides the end overlay")


func test_diplomacy_toggle_declares_and_makes_peace() -> void:
	# The Germanic tribes (faction 2) start neutral; the HUD toggle declares war and
	# then sues for peace, and the change is reflected in the rules immediately.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_false(map._state.at_war(0, 2), "Germanic tribes start at peace with Rome")
	map._on_diplomacy_toggled(2)
	assert_true(map._state.at_war(0, 2), "toggling at peace declares war")
	map._on_diplomacy_toggled(2)
	assert_false(map._state.at_war(0, 2), "toggling again sues for peace")


func test_player_sue_for_peace_imposes_truce() -> void:
	# the player's "Sue for Peace" toggle carries a truce, so the truce rules/UI
	# are reachable in normal play (not only via map-seeded peace).
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_true(map._state.at_war(0, 1), "Rome starts at war with the Gauls")
	map._on_diplomacy_toggled(1)
	assert_false(map._state.at_war(0, 1), "the toggle sues for peace")
	assert_gt(map._state.truce_remaining(0, 1), 0, "...and that peace carries a truce")


func test_truce_blocks_player_declare_war_toggle() -> void:
	# with an active truce, the HUD toggle can't re-declare war until it expires.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	# Germanic tribes (faction 2) start at peace with Rome; seed a truce on the pair.
	map._state.make_peace(0, 2, 3)
	map._on_diplomacy_toggled(2)
	assert_false(map._state.at_war(0, 2), "the truce blocks declaring war via the toggle")


func test_end_turn_runs_enemy_and_returns_to_player() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._on_end_turn()
	# Unless the AI somehow won outright (it can't from the start position), play
	# returns to Rome and the turn counter advances.
	if map._state.winner() == -1:
		assert_eq(map._state.current_faction, 0, "play returns to the player")
		assert_eq(map._state.turn, 2, "a full round advances the turn")


func test_the_enemy_judges_an_army_by_its_men_not_by_the_number_on_the_map() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var state = map._state
	state.current_faction = 1
	assert_true(state.at_war(0, 1), "precondition")
	for id: int in state.provinces:
		state.provinces[id]["regiments"] = []
		state.provinces[id]["owner"] = 1
	state.provinces[0]["owner"] = 0
	# Beside each other, worth 1.5 and 1.49 regiments, so 2 and 1 on the map. The defender's
	# home edge makes them the stronger.
	state.provinces[6]["regiments"] = [CampaignArmyRef.regiment("Infantry", 180)]
	state.provinces[0]["regiments"] = [CampaignArmyRef.regiment("Infantry", 179)]
	map._run_enemy_ai()
	assert_eq(state.owner_of(0), 0, "it does not attack as the underdog")
	assert_eq(state.regiments_of(6)[0]["count"], 180, "and stays where it is")
	state.provinces[0]["regiments"] = CampaignArmyRef.raise(1)
	map._run_enemy_ai()
	assert_eq(state.owner_of(0), 0, "nor when it has more men, but of a kind that the defenders beat")
	# A handful of men is 1 on the map, as a full regiment is.
	state.provinces[6]["regiments"] = CampaignArmyRef.raise(1)
	state.provinces[0]["regiments"] = [CampaignArmyRef.regiment("Infantry", 5)]
	map._run_enemy_ai()
	assert_eq(state.owner_of(0), 1, "but a full regiment takes a province that five men hold")


func test_the_enemy_looks_past_a_weak_neighbour_it_cannot_beat() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var state = map._state
	state.current_faction = 1
	for id: int in state.provinces:
		state.provinces[id]["regiments"] = []
		state.provinces[id]["owner"] = 1
	var near: Array = state.adjacency[6]
	state.provinces[6]["regiments"] = [CampaignArmyRef.regiment("Cavalry")]
	state.provinces[near[0]].merge({"owner": 0, "regiments": [CampaignArmyRef.regiment("Cavalry")]}, true)
	state.provinces[near[1]].merge({"owner": 0, "regiments": [
			CampaignArmyRef.regiment("Archers"), CampaignArmyRef.regiment("Archers")]}, true)
	assert_lt(state.weight_of(near[0]), state.weight_of(near[1]), "precondition: the horse weigh less")
	map._run_enemy_ai()
	assert_eq([state.owner_of(near[0]), state.owner_of(near[1])], [0, 1], "it rides down the archers")


func test_contested_attack_launches_battle_not_auto_resolve() -> void:
	# With auto-resolve off (the default), attacking a defended enemy province captures
	# the clash into CampaignBattle for the tactical battle instead of resolving it.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	# Narbonensis (0, Rome, army 5) -> Helvetia (6, Gauls, army 4): a real contested fight.
	assert_true(map._is_contested(0, 6), "precondition: Helvetia is a defended enemy province")
	# _capture_clash is the testable half of _launch_tactical_battle (which also swaps
	# scenes); it fills the holder the battle scene reads.
	map._state.learnt_in_a_fight = 0.4
	map._capture_clash(0, 6)
	assert_true(CampaignBattle.active, "a battle is now in flight")
	assert_eq(CampaignBattle.pending["learnt_in_a_fight"], 0.4, "the campaign sets how much it teaches")
	assert_eq(int(CampaignBattle.pending["from"]), 0)
	assert_eq(int(CampaignBattle.pending["to"]), 6)
	# Read the expected armies from the live state, not hardcoded map values, so a map
	# rebalance doesn't fail this with a misleading "capture is wrong" message.
	assert_eq(CampaignBattle.pending["attacker"], map._state.regiments_of(0), "the attacking army goes in")
	assert_eq(CampaignBattle.pending["defender"], map._state.regiments_of(6), "and the defending one")
	assert_eq(CampaignBattle.pending["attacker"].size(), 5, "regiment by regiment")
	assert_false(CampaignBattle.snapshot.is_empty(), "the pre-battle state is snapshotted")


func test_capture_clash_carries_the_defended_province_deployment_gap() -> void:
	# The defended province's ground decides how far apart the armies deploy: the
	# Gallic War data declares a gap for Celtica (id 2), which the loader carries onto
	# the live state and the capture copies (in metres) into the clash record.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_true(map._is_contested(0, 2), "precondition: Celtica is a defended enemy province")
	var celtica: Dictionary = map._state.provinces[2]
	assert_true(celtica.has("deployment_gap_m"), "the data's gap reached the live province record")
	map._capture_clash(0, 2)
	assert_eq(float(CampaignBattle.pending.get("deployment_gap_m", -1.0)),
			float(celtica["deployment_gap_m"]), "the declared gap rides along in the clash record")


func test_capture_clash_carries_the_country_of_the_defended_province() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._capture_clash(0, 6)
	assert_eq(CampaignBattle.pending["country"], "hills", "Helvetia lies among mountains")
	assert_eq(CampaignBattle.pending["country_seed"], Country.seed_of("Gallic War", 6))
	map._capture_clash(0, 1)
	assert_false(CampaignBattle.pending.has("country"), "Aquitania declares none")


func test_capture_clash_carries_the_river_between_the_two_provinces() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._capture_clash(0, 6)
	assert_eq(CampaignBattle.pending["river"]["name"], "Rhone", "between the Province and the Helvetii")
	assert_eq(CampaignBattle.pending["river_seed"], BorderRiver.seed_of("Gallic War", 6, 0))
	assert_almost_eq(CampaignBattle.pending["deployment_gap_m"], BorderRiver.gap_m(CampaignBattle.pending["river"]), 0.001)
	map._capture_clash(0, 1)
	assert_false(CampaignBattle.pending.has("river"), "none parts the Province from Aquitania")
	assert_false(CampaignBattle.pending.has("deployment_gap_m"),
			"Aquitania declares no deployment gap, so the clash leaves the battle at its default")


func test_a_rivers_name_reads_from_left_to_right_along_its_longest_reach() -> void:
	var map := (await _scene()).get_node("CampaignMap")
	var course := PackedVector2Array([Vector2(300, 0), Vector2(280, 10), Vector2(80, 60), Vector2(70, 80)])
	assert_eq(map.longest_reach(course), [Vector2(80, 60), Vector2(280, 10)], "drawn from right to left")
	course.reverse()
	assert_eq(map.longest_reach(course), [Vector2(80, 60), Vector2(280, 10)])


func test_resume_applies_won_battle_result() -> void:
	# Simulate returning from a battle the attacker won and confirm the map applies the
	# outcome (province captured with the reported survivors) and clears the holder.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_true(map._state.can_move(0, 6), "precondition: a legal contested attack")
	CampaignBattle.active = true
	CampaignBattle.snapshot = map._state.snapshot()
	CampaignBattle.pending = {
		"from": 0, "to": 6,
		"attacker": map._state.regiments_of(0),
		"defender": map._state.regiments_of(6),
	}
	var left: Array = [CampaignArmyRef.regiment("Archers", 41, 55.0, 0.4), CampaignArmyRef.regiment("Cavalry", 1)]
	CampaignBattle.result = {"attacker_won": true, "attacker": left, "defender": []}
	map._finish_battle_resume()
	assert_eq(map._state.owner_of(6), 0, "a won battle captures the province")
	assert_eq(map._state.regiments_of(6), left, "with the regiments that came through the battle")
	assert_eq(map._state.army_of(0), 0, "the attacking army left its origin")
	assert_true(CampaignBattle.result.is_empty(), "the holder is cleared after applying")


func test_the_hud_reads_out_an_army_and_the_end_of_a_fight() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	map._state.provinces[0]["regiments"] = [
		CampaignArmyRef.regiment("Cavalry"), CampaignArmyRef.regiment("Archers", 45), CampaignArmyRef.regiment("Cavalry", 60)]
	map._selected = 0
	map._refresh_hud()
	assert_string_contains(hud._selection_label.text, "2 Cavalry (140 men), 1 Archers (45 men)")
	# The Gauls hold Helvetia (6) and, next to it, Celtica (2), which has their larger army.
	var home: String = map._province_name(map._state._way_back(6))
	map._announce(map._state.resolve_attack(0, 6, {"attacker_won": true,
			"attacker": [CampaignArmyRef.regiment("Cavalry", 77)], "defender": [CampaignArmyRef.regiment("Infantry", 1)], "seconds": 170.0,
			"led": "led by your general"}))
	assert_string_contains(hud._flash_label.text, "with 77 men left; the defenders fall back to %s with 1 man." % home)
	assert_string_contains(hud._flash_label.text, "3 min battle, led by your general)")
	map._announce(map._state.resolve_attack(6, 2, {"attacker_won": false,
			"attacker": [], "defender": [CampaignArmyRef.regiment("Infantry", 30)]}))
	assert_string_contains(hud._flash_label.text, "repulsed; the attackers are lost.")


func test_a_long_message_keeps_within_the_window_and_stays_longer() -> void:
	var hud := (await _scene()).get_node("CampaignHUD")
	hud.flash("Short.")
	await get_tree().process_frame
	var low: float = hud._flash_label.get_global_rect().end.y
	assert_eq(hud._flash_label.get_line_count(), 1)
	assert_between(hud._flash_timer, 2.5, 3.0)
	hud.flash("The attackers fall back to Cisalpina with 212 men. ".repeat(5))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_gt(hud._flash_label.get_line_count(), 1, "it takes another line")
	assert_almost_eq(hud._flash_label.get_global_rect().end.y, low, 0.5, "upward, clear of the help line")
	assert_lte(hud._flash_label.get_global_rect().end.x, hud.get_viewport().get_visible_rect().end.x)
	assert_gt(hud._flash_timer, 10.0, "time to read it")


# --- campaign clock wiring -------------------------------------------------

func test_clock_starts_paused_and_reads_day_one() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	assert_true(map._clock.is_paused(), "a freshly opened campaign waits for the player")
	assert_eq(map._clock.tick(), 0, "no campaign time has passed")
	assert_string_contains(hud._clock_label.text, "Day 1, 00:00", "the HUD shows the date")
	assert_string_contains(hud._clock_label.text, "paused", "and says time is stopped")
	assert_eq(hud._pause_button.text, "Resume", "the button offers to start time")


func test_hud_buttons_drive_pause_and_speed() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	map._on_pause_pressed()
	assert_false(map._clock.is_paused(), "the pause button resumes a stopped clock")
	assert_eq(hud._pause_button.text, "Pause", "and the button now offers to stop it")
	map._on_speed_pressed()
	assert_eq(map._clock.speed(), 2.0, "the speed button steps up the ladder")
	assert_eq(hud._speed_button.text, "Speed 2x", "and the label follows")
	map._on_pause_pressed()
	assert_true(map._clock.is_paused(), "pressing pause again stops time")


func test_space_and_number_keys_control_time() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_true(map._on_clock_key(KEY_SPACE), "space is a time control")
	assert_false(map._clock.is_paused(), "space resumes a paused clock")
	assert_true(map._on_clock_key(KEY_3), "the number row is a time control")
	assert_eq(map._clock.speed(), 4.0, "the third rung of the ladder")
	map._on_clock_key(KEY_SPACE)
	assert_true(map._clock.is_paused(), "space pauses a running clock")
	assert_true(map._on_clock_key(KEY_2), "picking a speed while paused")
	assert_false(map._clock.is_paused(), "...also resumes time")
	assert_false(map._on_clock_key(KEY_K), "an unrelated key is not a time control")


func test_process_advances_the_clock_only_while_running() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	map._process(1.0)
	assert_eq(map._clock.tick(), 0, "a paused clock ignores elapsed time")
	map._on_pause_pressed()
	map._process(1.0)
	assert_gt(map._clock.tick(), 0, "a running clock advances")
	assert_string_contains(hud._clock_label.text, "Day 1", "and pushes the new date")


func test_process_stops_the_clock_when_the_campaign_is_won() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	map._on_pause_pressed()
	# Hand every province to Rome, which is the victory condition.
	for id in map._state.provinces:
		map._state.provinces[id]["owner"] = 0
	map._process(1.0)
	assert_true(map._clock.is_paused(), "time stops for a decided campaign")
	assert_string_contains(hud._clock_label.text, "paused",
			"and the readout says so rather than standing at a stale running date")
	assert_eq(hud._pause_button.text, "Resume", "the button follows the stopped clock")


func test_move_announces_its_ground_distance() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var hud := s.get_node("CampaignHUD")
	var c := _centroids()
	# Narbonensis (0) reinforcing Cisalpina (5): both Roman, so no battle launches.
	map._on_click(c[0])
	map._on_click(c[5])
	assert_string_contains(hud._flash_label.text, "Reinforced", "the move resolved")
	assert_string_contains(hud._flash_label.text, "km march", "and reported its distance")


func test_march_label_declines_an_unknown_province() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	assert_eq(map._march_label(0, 999), "", "no distance to a province that does not exist")
	assert_ne(map._march_label(0, 5), "", "but a real pair measures")


func test_clock_freezes_across_a_tactical_battle() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._on_pause_pressed()
	map._process(4.0)
	var launched_at: int = map._clock.tick()
	assert_gt(launched_at, 0, "precondition: time has passed before the clash")
	map._capture_clash(0, 6)
	assert_eq(CampaignBattle.campaign_tick, launched_at, "the tick rides the scene swap")

	# A second scene stands in for the post-battle reload, which rebuilds from scratch.
	CampaignBattle.result = {"attacker_won": true, "attacker": CampaignArmyRef.raise(2), "defender": []}
	var returned = await _scene()
	var resumed := returned.get_node("CampaignMap")
	assert_eq(resumed._clock.tick(), launched_at, "the campaign resumes where it stopped")
	assert_true(resumed._clock.is_paused(), "and hands the world back to the player")


func test_a_battle_costs_the_campaign_the_time_it_took() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._clock.set_tick(7, 3000.0)
	map._capture_clash(0, 6)
	CampaignBattle.result = {"attacker_won": true, "attacker": CampaignArmyRef.raise(2), "defender": [], "seconds": 960.0}
	var returned = await _scene()
	var resumed := returned.get_node("CampaignMap")
	assert_eq(resumed._clock.tick(), 8, "fifty minutes and sixteen more make an hour")
	assert_almost_eq(resumed._clock.seconds_past(), 360.0, 0.001, "and six minutes")
	assert_string_contains(returned.get_node("CampaignHUD")._clock_label.text, "Day 1, 08:06")
	assert_eq(CampaignBattle.campaign_seconds_past, 0.0, "nothing is left to charge twice")


func test_a_battle_settled_on_the_map_is_charged_too() -> void:
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._on_auto_resolve_toggled(true)
	map._selected = 0
	map._on_click(map._map["provinces"][6]["label"])
	var players: float = map._clock.seconds_past()
	assert_gt(players, 0.0, "the player's own")
	map._state.declare_war(1, 2)
	map._state.provinces[7]["regiments"] = CampaignArmyRef.raise(30)
	map._state.current_faction = 2
	map._run_enemy_ai()
	assert_gt(map._clock.tick() * 3600.0 + map._clock.seconds_past(), players, "and a rival's")


func test_space_reaches_the_clock_through_unhandled_input() -> void:
	# The routing the scene actually uses, as opposed to calling _on_clock_key
	# directly: a key event has to reach the clock before the player-turn gate, so
	# pausing to look around works on any faction's turn.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	var press := InputEventKey.new()
	press.keycode = KEY_SPACE
	press.pressed = true
	map._unhandled_input(press)
	assert_false(map._clock.is_paused(), "space resumed time through the input path")


func test_a_half_built_scene_never_crashes_the_clock_or_the_map() -> void:
	# Every accessor guards against the substrate not being there yet -- the scene
	# builds its state before the sibling HUD exists, and a map that failed to load
	# leaves the overlay empty. Drive each guard rather than trusting it by reading.
	var s = await _scene()
	var map := s.get_node("CampaignMap")
	map._geo = null
	map._projection = null
	assert_eq(map._province_at(Vector2(10, 10)), -1, "no overlay resolves no province")
	assert_eq(map._march_label(0, 5), "", "and measures no march")
	map._clock = null
	assert_false(map._on_clock_key(KEY_SPACE), "a clockless map has no time controls")
	map._refresh_clock()
	map._process(1.0)
	assert_null(map._clock, "and neither call resurrected one")


func test_hud_clock_readout_is_inert_before_it_is_built() -> void:
	# CampaignMap._ready pushes to the HUD before the HUD's own _ready has made its
	# labels, so update_clock has to no-op rather than fault on a null label.
	var hud = preload("res://scripts/campaign/CampaignHUD.gd").new()
	autofree(hud)
	hud.update_clock("Day 1, 00:00", true, 1.0)
	assert_null(hud._clock_label, "nothing to push to, and nothing crashed")
