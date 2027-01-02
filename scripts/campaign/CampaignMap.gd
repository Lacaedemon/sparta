extends Node2D
## Campaign map view + controller (M2). Renders the province polygons, turns
## mouse clicks into move/attack orders against the headless CampaignState, runs a
## simple enemy turn, and reports turn/selection/victory to the HUD.
##
## Single-player: the human plays faction 0 (Rome); ending the turn runs the Gallic
## AI, then hands play back. A player attack on a defended enemy province is fought
## out in the tactical battle (M3) unless "auto-resolve" is on; AI attacks and
## undefended moves always resolve in CampaignState.

const CampaignCommandRef = preload("res://scripts/campaign/CampaignCommand.gd")
const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const CampaignLoader = preload("res://scripts/campaign/CampaignLoader.gd")
const Campaigns = preload("res://scripts/campaign/Campaigns.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignClockRef = preload("res://scripts/campaign/CampaignClock.gd")
const CampaignCalendarRef = preload("res://scripts/campaign/CampaignCalendar.gd")
const CampaignGeographyRef = preload("res://scripts/campaign/CampaignGeography.gd")
const CampaignProjectionRef = preload("res://scripts/campaign/CampaignProjection.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")
const MarchesEnd = preload("res://scripts/campaign/MarchesEnd.gd")
const MarchNews = preload("res://scripts/campaign/MarchNews.gd")
const FoodNews = preload("res://scripts/campaign/FoodNews.gd")
const RealTime = preload("res://scripts/campaign/RealTime.gd")
const CampaignSightRef = preload("res://scripts/campaign/CampaignSight.gd")
const DistanceLegendRef = preload("res://scripts/DistanceLegend.gd")

const PLAYER_FACTION := 0
const BATTLE_SCENE := "res://scenes/Battle.tscn"

@onready var _hud = $"../CampaignHUD"

var _map: Dictionary
var _state
var _selected: int = -1   # province id the player has selected, or -1
var _raised: int = 0      # men who joined the player's armies at the end of their last turn
# Campaign time: a pausable fixed-tick clock (see CampaignClock). It starts paused so
# a freshly opened campaign waits for the player, and freezes for the duration of a
# tactical battle -- the scene swap carries its tick through CampaignBattle.
var _clock
var _ticks_per_day: int = CampaignCalendarRef.DEFAULT_TICKS_PER_DAY
# The campaign in real time, and the last tick of the clock that it has lived through.
var _real_time
var _lived: int = 0
# Continuous substrate: the province polygon overlay and the campaign's own
# projection, so a map position resolves to a province and a march reads in metres.
var _geo
var _projection
# When false (default), a player attack on a defended enemy province is fought out
# in the tactical battle; when true it's auto-resolved on the map ("quick
# resolve"). AI attacks always auto-resolve regardless.
var _auto_resolve: bool = false


func _ready() -> void:
	if _hud != null:
		_hud.end_turn_pressed.connect(_on_end_turn)
		_hud.restart_pressed.connect(_restart)
		_hud.menu_pressed.connect(_to_menu)
		_hud.diplomacy_toggled.connect(_on_diplomacy_toggled)
		_hud.auto_resolve_toggled.connect(_on_auto_resolve_toggled)
		_hud.pause_pressed.connect(_on_pause_pressed)
		_hud.speed_pressed.connect(_on_speed_pressed)
		_hud.fog_toggled.connect(_show_anew)
		_hud.real_time_toggled.connect(_show_anew)
		_hud.food_toggled.connect(_show_anew)
	# Build the state synchronously so _draw always has a valid map, but defer the
	# first HUD push: this node's _ready runs before its sibling HUD's, so the HUD's
	# labels don't exist yet here.
	_build_state()
	# Returning from a tactical battle: restore the pre-battle campaign state
	# (the scene swap destroyed it) so _draw shows the real board, then apply the
	# battle's outcome once the HUD exists (it needs to flash/announce + maybe end).
	var resumed := _resume_from_battle()
	queue_redraw()
	if resumed:
		_finish_battle_resume.call_deferred()
	else:
		_refresh_hud.call_deferred()


func _start_campaign() -> void:
	# Used for restart, when the HUD is already up — refresh immediately.
	_build_state()
	if _hud != null:
		_hud.reset_for_new_campaign()   # clear the end overlay, re-enable End Turn
	_refresh_hud()
	queue_redraw()


func _build_state() -> void:
	# Load the campaign the menu selected; fall back to the default if it failed to
	# load so the scene is never left without a map.
	_map = CampaignLoader.load_map(Campaigns.selected_path)
	if _map.is_empty():
		# Recoverable: fall back to the default campaign.
		push_warning("Campaign: could not load '%s'; using the default." % Campaigns.selected_path)
		_map = CampaignLoader.load_map(Campaigns.DEFAULT_PATH)
	if _map.is_empty():
		# Even the default failed (shipped data broken). Keep a valid empty state so
		# nothing crashes; the draw/input/HUD paths guard against an empty map.
		push_error("Campaign: default map '%s' is also unreadable." % Campaigns.DEFAULT_PATH)
	_state = CampaignStateRef.new(_map)
	_state.food.on = CampaignBattle.armies_eat
	_raised = 0
	_selected = -1
	_build_substrate()


## Build the map-position machinery around the loaded map: the province overlay, the
## campaign's projection, and a fresh clock. Each reads its parameters from the map
## data where it supplies them, so a campaign can set its own ground and day length.
## CampaignLoader validates and carries those keys through, so a degenerate day length
## or ground scale is rejected at load rather than arriving here.
func _build_substrate() -> void:
	_geo = CampaignGeographyRef.new(_map)
	var origin := CampaignProjectionRef.origin_of(_map)
	_projection = CampaignProjectionRef.new(
			origin.x, origin.y, CampaignProjectionRef.metres_per_unit_of(_map))
	_ticks_per_day = int(_map.get("ticks_per_day", CampaignCalendarRef.DEFAULT_TICKS_PER_DAY))
	_clock = CampaignClockRef.new()
	_real_time = RealTime.new(_ticks_per_day, _march_m)
	_lived = 0


# --- input ----------------------------------------------------------------

## Campaign time runs here and nowhere else: the clock converts real seconds into
## whole ticks, and only the tick count reaches anything downstream. Rendering and
## the HUD read the tick; the simulation never reads the wall clock.
func _process(delta: float) -> void:
	if _clock == null or _state == null:
		return
	if _state.winner() != CampaignStateRef.NO_WINNER:
		# A decided campaign stops the world. Push the stop once, on the transition, so
		# the readout greys out and says "(paused)" instead of standing at the last date
		# it happened to be pushed while time is in fact stopped.
		if not _clock.is_paused():
			_clock.set_paused(true)
			_refresh_clock()
		return
	if _clock.advance(delta) > 0:
		if CampaignBattle.real_time:
			_live_to_now()
		_lived = _clock.tick()
		_refresh_clock()


## In real time, live through every tick that the clock has gone on by. A battle that the player is
## to fight stops the clock at its own tick.
func _live_to_now() -> void:
	while _lived < _clock.tick() and not _check_winner():
		_lived += 1
		var told: Dictionary = _real_time.step(_state, _lived, PLAYER_FACTION)
		_raised = told["men"] if told["men"] > 0 else _raised
		if _hud != null and not told["news"].is_empty():
			_hud.flash("\n".join(told["news"]))
		_tell_of_the_hungry()
		var battle: Dictionary = _settle_what_is_due()
		if not battle.is_empty():
			_clock.set_tick(_lived, _clock.seconds_past())
			_launch_tactical_battle(battle["column"]["from"], battle["column"]["to"], battle)
			return
	if _selected != -1 and not _is_ready(_selected):
		_selected = -1
	_refresh_hud()
	queue_redraw()


## Settle what comes of every column that has arrived or met a foe. Returns the first fight that the
## player is to fight out himself, or an empty dictionary.
func _settle_what_is_due() -> Dictionary:
	var due: Dictionary = Marches.next_due(_state, PLAYER_FACTION)
	while not due.is_empty():
		if due["column"]["faction"] == PLAYER_FACTION and not _auto_resolve and MarchesEnd.is_a_fight(_state, due):
			return due
		_tell_of_a_march(MarchesEnd.settle(_state, due))
		due = Marches.next_due(_state, PLAYER_FACTION)
	return {}


func _tell_of_a_march(result: Dictionary) -> void:
	_charge_battle(result)
	var text: String = MarchNews.came_of_it(_state, result, PLAYER_FACTION)
	if _hud != null and text != "":
		_hud.flash(text)


func _tell_of_the_hungry() -> void:
	var text: String = FoodNews.of_the_hungry(_state, PLAYER_FACTION)
	if _hud != null and text != "":
		_hud.flash(text)


func _unhandled_input(event: InputEvent) -> void:
	if _state == null or _state.winner() != CampaignStateRef.NO_WINNER:
		return
	# Time controls stay live whoever is to act: pausing to look around is never
	# gated on it being your move.
	if event is InputEventKey and event.pressed and not event.echo:
		if _on_clock_key(event.keycode):
			return
	if _state.current_faction != PLAYER_FACTION:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_on_click(get_global_mouse_position())


## Keyboard time controls: space pauses/resumes, the number row picks a speed off the
## clock's ladder. Returns true when the key was a time control.
func _on_clock_key(keycode: int) -> bool:
	if _clock == null:
		return false
	if keycode == KEY_SPACE:
		_clock.toggle_pause()
	elif keycode >= KEY_1 and keycode < KEY_1 + _clock.speeds.size():
		_clock.set_speed_index(keycode - KEY_1)
		_clock.set_paused(false)
	else:
		return false
	_refresh_clock()
	return true


func _on_pause_pressed() -> void:
	if _clock != null:
		_clock.toggle_pause()
		_refresh_clock()


func _on_speed_pressed() -> void:
	if _clock != null:
		_clock.cycle_speed()
		_clock.set_paused(false)
		_refresh_clock()


## The clock pays what the clash in `result` took, whether it was fought out or settled on the map.
func _charge_battle(result: Dictionary) -> void:
	if _clock == null or result.get("seconds", 0.0) <= 0.0:
		return
	_clock.charge(result["seconds"], CampaignCalendarRef.seconds_per_tick(_ticks_per_day))
	_refresh_clock()


func _refresh_clock() -> void:
	if _hud == null or _clock == null:
		return
	_hud.update_clock(
			CampaignCalendarRef.label(_clock.tick(), _ticks_per_day, _clock.seconds_past()),
			_clock.is_paused(),
			_clock.speed())


## Whether the player can give the army in `id` an order now.
func _is_ready(id: int) -> bool:
	return _state.owner_of(id) == PLAYER_FACTION and _state.army_of(id) > 0 \
			and (CampaignBattle.real_time or not _state.has_acted(id))


## Whether the army in `from_id` may be ordered to `to_id`.
func _may_go(from_id: int, to_id: int) -> bool:
	return Marches.may_set_out(_state, from_id, to_id) if CampaignBattle.real_time \
			else _state.can_move(from_id, to_id)


## In real time a click on a column of the player's turns it back. Returns whether one stood there,
## within `reach` of the click.
func _turned_a_column_back(pos: Vector2, reach: float = 16.0) -> bool:
	for column: Dictionary in _state.marches:
		if column["faction"] == PLAYER_FACTION and MarchNews.place_of(column, _geo.centre).distance_to(pos) <= reach:
			Marches.turn_about(column)
			if _hud != null:
				_hud.flash("Your army turns back to %s, %d day(s) away." % [
						_province_name(column["to"]), MarchNews.days_left(column)])
			return true
	return false


func _on_click(pos: Vector2) -> void:
	if _turned_a_column_back(pos):
		queue_redraw()
		return
	var hit := _province_at(pos)
	if hit == -1:
		_selected = -1
		_refresh_hud()
		queue_redraw()
		return

	if _selected == -1:
		# First click: select one of your own armies.
		if _is_ready(hit):
			_selected = hit
	elif hit == _selected:
		_selected = -1
	elif CampaignBattle.real_time and _may_go(_selected, hit):
		var column: Dictionary = _real_time.send(_state, _selected, hit)
		if _hud != null:
			_hud.flash("Your army sets out for %s: %s, %d day(s). Click it to turn it back." % [
					_province_name(hit), _march_label(_selected, hit), MarchNews.days_left(column)])
		_selected = -1
	elif _may_go(_selected, hit):
		if not _auto_resolve and _is_contested(_selected, hit):
			# A defended enemy province: fight it out in the tactical battle. This
			# swaps scenes, so stop here — the rest resumes in _ready on return.
			_launch_tactical_battle(_selected, hit)
			return
		var result: Dictionary = _state.move_or_attack(_selected, hit)
		_charge_battle(result)
		_announce(result)
		_selected = -1
		_check_winner()
	else:
		# Clicking another own, ready army re-targets the selection; otherwise clear.
		if _is_ready(hit):
			_selected = hit
		else:
			_selected = -1
	_refresh_hud()
	queue_redraw()


## Which province a map position falls in -- a derived point-in-polygon fact rather
## than a stored slot, which is what lets positions become continuous underneath the
## political overlay. -1 when the click missed every province.
func _province_at(pos: Vector2) -> int:
	if _geo == null:
		return CampaignGeographyRef.NO_PROVINCE
	return _geo.province_at(pos)


## Ground distance between two provinces' centres, as a player-facing metric label
## ("135 km"): the projection turns plane units into metres, DistanceLegend renders
## them, so a campaign distance reads in the same units a battle one does.
func _march_label(from_id: int, to_id: int) -> String:
	if _geo == null or _projection == null:
		return ""
	if not _geo.has_province(from_id) or not _geo.has_province(to_id):
		return ""
	return DistanceLegendRef.label_text(_march_m(from_id, to_id))


func _march_m(from_id: int, to_id: int) -> float:
	return _projection.distance_m(_geo.centre(from_id), _geo.centre(to_id))


# --- tactical battle hand-off (M3) ----------------------------------

## True if moving from->to is a real fight: a defended province of a faction the
## mover is at war with — as opposed to reinforcing a friendly province, walking into
## an undefended one, or a peace-faction province. Only a real fight launches the
## tactical battle. Self-contained (doesn't assume the can_move guard at its call site).
func _is_contested(from_id: int, to_id: int) -> bool:
	var from_owner: int = _state.owner_of(from_id)
	var to_owner: int = _state.owner_of(to_id)
	return to_owner != from_owner and _state.army_of(to_id) > 0 \
			and _state.at_war(from_owner, to_owner)


## Stash the clash + a snapshot of the campaign in CampaignBattle and switch to the
## tactical battle scene. Control returns via _ready -> _resume_from_battle().
func _launch_tactical_battle(from_id: int, to_id: int, due: Dictionary = {}) -> void:
	_capture_clash(from_id, to_id, due)
	get_tree().change_scene_to_file(BATTLE_SCENE)


## Populate CampaignBattle with the clash context + a pre-battle snapshot. Split from
## the scene swap so the capture is unit-testable without changing scenes. In real time `due` is
## the column that fights, and the foe it met (CampaignMarches.next_due).
func _capture_clash(from_id: int, to_id: int, due: Dictionary = {}) -> void:
	var on_the_road: bool = not due.is_empty() and not due["foe"].is_empty()
	var attacker: int = _state.owner_of(from_id) if due.is_empty() else due["column"]["faction"]
	var defender: int = due["foe"]["faction"] if on_the_road else _state.owner_of(to_id)
	var colors: Array = _map.get("faction_colors", [])
	CampaignBattle.active = true
	CampaignBattle.result = {}
	CampaignBattle.snapshot = _state.snapshot()
	# Campaign time freezes for the whole world while the battle is fought, so the
	# tick has to survive the scene swap alongside the state it belongs to.
	CampaignBattle.campaign_tick = _clock.tick() if _clock != null else 0
	CampaignBattle.campaign_seconds_past = _clock.seconds_past() if _clock != null else 0.0
	CampaignBattle.pending = {
		"from": from_id,
		"to": to_id,
		"attacker": _state.regiments_of(from_id).duplicate(true),
		"defender": _state.regiments_of(to_id).duplicate(true),
		"learnt_in_a_fight": _state.learnt_in_a_fight,
		"attacker_name": _faction_name(attacker),
		"defender_name": _faction_name(defender),
		"attacker_color": colors[attacker] if attacker < colors.size() else Color.SKY_BLUE,
		"defender_color": colors[defender] if defender < colors.size() else Color.RED,
		"to_name": str(_state.provinces[to_id]["name"]),
	}
	if not due.is_empty():
		CampaignBattle.pending["column"] = _state.marches.find(due["column"])
		CampaignBattle.pending["foe"] = _state.marches.find(due["foe"]) if on_the_road else -1
		CampaignBattle.pending["attacker"] = due["column"]["regiments"].duplicate(true)
		CampaignBattle.pending["defender"] = MarchesEnd.foes(_state, due).duplicate(true)
	# The defended province decides how far apart the two armies deploy, when its
	# campaign data declares a gap; otherwise the key stays absent and the battle
	# opens at its default line gap. Two armies that meet on the road stand in no province yet.
	var defended: Dictionary = {} if on_the_road else _state.provinces[to_id]
	if defended.has("deployment_gap_m"):
		CampaignBattle.pending["deployment_gap_m"] = float(defended["deployment_gap_m"])
	# And what country they meet in, with the place's own seed, so that every battle fought over
	# one province finds the same ground.
	if defended.has("country"):
		CampaignBattle.pending["country"] = defended["country"]
		CampaignBattle.pending["country_seed"] = Country.seed_of(str(_map.get("name", "")), to_id)
	# And the river they meet over, with the room that both need to draw up clear of it.
	var river: Dictionary = {} if on_the_road else BorderRiver.between(_map.get("rivers", []), from_id, to_id)
	if not river.is_empty():
		CampaignBattle.pending["river"] = river
		CampaignBattle.pending["river_seed"] = BorderRiver.seed_of(str(_map.get("name", "")), from_id, to_id)
		CampaignBattle.pending["deployment_gap_m"] = maxf(BorderRiver.gap_m(river),
				CampaignBattle.pending.get("deployment_gap_m", 0.0))


## On load, if we're coming back from a campaign-launched battle, restore the
## pre-battle state onto the freshly map-built state. Returns true if it resumed.
func _resume_from_battle() -> bool:
	if not CampaignBattle.active or CampaignBattle.result.is_empty():
		return false
	_state.restore(CampaignBattle.snapshot)
	# Resume the frozen clock where the battle interrupted it, still paused. What the battle
	# took is charged once its outcome is applied (_finish_battle_resume). An
	# absolute restore, not an advance: the clock is freshly built here today, and
	# adding to one that had already run would silently double the campaign date.
	if _clock != null:
		_clock.set_tick(CampaignBattle.campaign_tick, CampaignBattle.campaign_seconds_past)
		_lived = _clock.tick()
	_selected = -1
	return true


## Apply the battle's outcome and finish the player's interrupted order, once the HUD
## is up (deferred from _ready). Mirrors the auto-resolve path's announce + win check.
func _finish_battle_resume() -> void:
	var clash: Dictionary = CampaignBattle.pending
	var outcome: Dictionary = CampaignBattle.result
	var from_id := int(clash["from"])
	var to_id := int(clash["to"])
	if clash.has("column"):
		var due := {"column": _state.marches[clash["column"]],
				"foe": _state.marches[clash["foe"]] if clash["foe"] != -1 else {}}
		CampaignBattle.clear()
		_tell_of_a_march(MarchesEnd.fought(_state, due, outcome))
		if not _check_winner():
			_refresh_hud()
			queue_redraw()
		return
	# resolve_attack trusts the clash was validated at launch; the restored snapshot
	# reproduces that exact pre-battle state, so the move is legal again here. Assert it
	# so a snapshot that doesn't round-trip fails loudly instead of corrupting state.
	assert(_state.can_move(from_id, to_id),
			"battle resume: restored state isn't a legal pre-battle move (snapshot drift)")
	var result: Dictionary = _state.resolve_attack(from_id, to_id, outcome)
	CampaignBattle.clear()
	_charge_battle(result)
	_announce(result)
	if not _check_winner():
		_refresh_hud()
		queue_redraw()


func _show_anew() -> void:
	_state.food.on = CampaignBattle.armies_eat
	_refresh_hud()
	queue_redraw()


func _on_auto_resolve_toggled(on: bool) -> void:
	_auto_resolve = on


# --- turn flow ------------------------------------------------------------

func _on_end_turn() -> void:
	if _state == null or _state.winner() != CampaignStateRef.NO_WINNER or CampaignBattle.real_time:
		return
	if _state.current_faction != PLAYER_FACTION:
		return
	_selected = -1
	_raised = _state.end_turn()   # -> first non-player faction
	# Run every AI faction in turn until control returns to the player. With three+
	# factions this may be several factions (e.g. Gauls then the Germanic tribes).
	# end_turn() advances current_faction with `% n`, and PLAYER_FACTION is part of
	# that rotation, so control is guaranteed back to the player within n-1 steps —
	# the loop always terminates (no infinite-loop risk).
	while _state.current_faction != PLAYER_FACTION:
		_run_ai_diplomacy()
		_run_enemy_ai()
		if _check_winner():
			return
		_state.end_turn()
	_tell_of_the_hungry()
	_refresh_hud()
	queue_redraw()


## Before its military moves, the current AI faction reconsiders war/peace and
## the resulting declarations/peaces are flashed so the player sees the world shift.
## CampaignState.run_ai_diplomacy holds the (deterministic) decision logic.
func _run_ai_diplomacy() -> void:
	var messages: Array = _state.run_ai_diplomacy(_state.current_faction)
	if _hud == null or messages.is_empty():
		return
	# flash() shows a single transient line, so join this faction's notices into one
	# message — otherwise a peace + war declaration in the same turn would clobber each
	# other and only the last would be seen.
	_hud.flash("\n".join(messages))


## The current AI faction's moves: first each ready army that can win attacks, then those
## short of food look for it, and the rest gather (CampaignCommand).
func _run_enemy_ai() -> void:
	for orders: Callable in CampaignCommandRef.orders():
		for id: int in _state.movable_provinces(_state.current_faction):
			var to: int = orders.call(_state, id)
			if to != CampaignCommandRef.STAY and _state.can_move(id, to):
				_charge_battle(_state.move_or_attack(id, to))


func _check_winner() -> bool:
	var w: int = _state.winner()
	if w == CampaignStateRef.NO_WINNER:
		return false
	_selected = -1
	queue_redraw()
	var won := w == PLAYER_FACTION
	var who: String = _state.faction_names[w] if w < _state.faction_names.size() else "Someone"
	var msg := "🏆 Victory — %s conquers all!" % _state.faction_names[PLAYER_FACTION] if won \
			else "☠ Defeat — overrun by %s." % who
	if _hud != null:
		_hud.show_victory(msg)
	return true


# --- HUD glue -------------------------------------------------------------

func _refresh_hud() -> void:
	if _hud == null:
		return
	var faction: int = _state.current_faction
	var fname: String = _state.faction_names[faction] if faction < _state.faction_names.size() else "?"
	var colors: Array = _map.get("faction_colors", [])
	var color: Color = colors[faction] if faction < colors.size() else Color.WHITE
	_hud.update_turn(_state.turn, fname, color, _state.ruler_name(faction),
			_state.year.label() if _state.food.on else "")
	_hud.update_standings(_standings())
	_hud.update_diplomacy(_diplomacy_entries())
	_hud.update_real_time(_state.marches.is_empty())
	if _selected != -1:
		_hud.update_selection("Selected: %s: %s%s. Pick an adjacent province to move or attack." \
				% [_province_name(_selected), CampaignArmyRef.label(_state.regiments_of(_selected)),
				FoodNews.of_an_army(_state, _selected)])
	else:
		_hud.update_selection("%sClick one of your armies (blue), then an adjacent province." \
				% ("" if _raised == 0 else "%s joined your armies. " % CampaignArmyRef.count_label(_raised)))
	_refresh_clock()


func _standings() -> String:
	var counts := {}
	for id in _state.provinces:
		var o: int = _known_of(id)["owner"]
		counts[o] = int(counts.get(o, 0)) + 1
	var parts: Array[String] = []
	for f in _state.faction_names.size():
		parts.append("%s: %d" % [_state.faction_names[f], int(counts.get(f, 0))])
	if counts.has(CampaignSightRef.NOBODY):
		parts.append("unseen: %d" % counts[CampaignSightRef.NOBODY])
	return "   ".join(parts)


func _announce(result: Dictionary) -> void:
	if _hud == null or not result.get("ok", false):
		return
	var to_name: String = _province_name(result["to"])
	var text := ""
	if not result["combat"]:
		# Distinguish merging into a friendly province from taking an undefended one
		# (owner_of(to) is the player in both cases, so use the result's flag).
		text = "Reinforced %s." % to_name if result.get("reinforced", false) \
				else "Occupied %s." % to_name
	elif result["attacker_won"]:
		text = "%s taken from %s with %s left; %s" % [
				to_name, _faction_name(int(result["defender_owner"])),
				CampaignArmyRef.count_label(result["attacker_men"]),
				_fate("the defenders", result["defender_men"], result["fell_back_to"])]
	else:
		text = "Assault on %s repulsed; %s" % [
				to_name, _fate("the attackers", result["attacker_men"], result["fell_back_to"])]
	# How far the army actually marched, so the map's distances are legible as ground
	# rather than as pixels -- the substrate's first player-visible consequence.
	var notes: PackedStringArray = []
	var march := _march_label(int(result.get("from", -1)), int(result["to"]))
	if march != "":
		notes.append("%s march" % march)
	if result.get("seconds", 0.0) > 0.0:
		notes.append("%d min battle" % maxi(1, roundi(result["seconds"] / 60.0)))
	if result.get("led", "") != "":
		notes.append(result["led"])
	if not notes.is_empty():
		text += " (%s)" % ", ".join(notes)
	_hud.flash(text)


## What became of the beaten side: "the defenders fall back to Celtica with 212 men."
func _fate(who: String, men: int, to_id: int) -> String:
	if to_id == CampaignStateRef.NOWHERE:
		return "%s are lost." % who
	return "%s fall back to %s with %s." % [who, _province_name(to_id), CampaignArmyRef.count_label(men)]


## What the player knows of the province `id`: with the fog of war off, how it stands.
func _known_of(id: int) -> Dictionary:
	return _state.sight.of(_state, PLAYER_FACTION, id) if Settings.fog_of_war \
			else CampaignSightRef.now(_state, id)


func _province_name(id: int) -> String:
	return str(_state.provinces[id]["name"])


## Diplomacy rows for the HUD: one per *other* faction that still owns a province,
## with its colour and whether the player is at war with it. Eliminated factions drop
## off (nothing left to negotiate over).
func _diplomacy_entries() -> Array:
	var owns := {}
	for id in _state.provinces:
		owns[_state.owner_of(id)] = true
	var colors: Array = _map.get("faction_colors", [])
	var entries: Array = []
	for f in _state.faction_names.size():
		if f == PLAYER_FACTION or not owns.has(f):
			continue
		entries.append({
			"id": f,
			"name": _state.faction_names[f],
			"color": colors[f] if f < colors.size() else Color.WHITE,
			"at_war": _state.at_war(PLAYER_FACTION, f),
			"truce": _state.truce_remaining(PLAYER_FACTION, f),
		})
	return entries


## Toggle the player's stance toward `fid`: sue for peace if at war, else declare war.
## A free action on the player's turn while the war is undecided; re-evaluates legal
## moves and redraws so newly-(il)legal targets update immediately.
func _on_diplomacy_toggled(fid: int) -> void:
	if _state == null or _state.winner() != CampaignStateRef.NO_WINNER:
		return
	if _state.current_faction != PLAYER_FACTION:
		return
	var fname: String = _faction_name(fid)
	if _state.at_war(PLAYER_FACTION, fid):
		# Suing for peace carries a commitment: a default truce blocks re-declaring war
		# for a few turns. Without it the truce UI/rules would be unreachable in
		# normal play (only map-seeded peace would ever set one).
		var truce: int = CampaignStateRef.DEFAULT_TRUCE_TURNS
		_state.make_peace(PLAYER_FACTION, fid, truce)
		if _hud != null:
			_hud.flash("Made peace with %s (truce: %d turns)." % [fname, truce])
	elif _state.declare_war(PLAYER_FACTION, fid):
		if _hud != null:
			_hud.flash("Declared war on %s!" % fname)
	else:
		# A truce blocks re-declaring war until it expires.
		if _hud != null:
			_hud.flash("Truce with %s — %d turn(s) left." % [fname, _state.truce_remaining(PLAYER_FACTION, fid)])
	# A stance change can invalidate the current selection's targets; keep it simple.
	_refresh_hud()
	queue_redraw()


func _faction_name(idx: int) -> String:
	return _state.faction_names[idx] if idx >= 0 and idx < _state.faction_names.size() else "the enemy"


func _restart() -> void:
	_start_campaign()


func _to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")


# --- rendering ------------------------------------------------------------

func _draw() -> void:
	# Sea backdrop behind the provinces (covers the viewport at any size).
	draw_rect(get_viewport_rect(), Color(0.16, 0.28, 0.40))
	var colors: Array = _map.get("faction_colors", [])
	var font := ThemeDB.fallback_font
	for p in _map.get("provinces", []):
		var id := int(p["id"])
		var poly: PackedVector2Array = p["polygon"]
		var known: Dictionary = _known_of(id)
		var base: Color = known_color(known, colors)
		# Dim provinces whose army has already acted so the player sees what's spent.
		var fill := base
		if _state.has_acted(id) and not CampaignBattle.real_time:
			fill = base.darkened(0.25)
		draw_colored_polygon(poly, fill)

		# Outline: bright white for the selection, soft dark edge otherwise.
		var outline := Color(1, 1, 1, 0.9) if id == _selected else Color(0, 0, 0, 0.45)
		var width := 3.0 if id == _selected else 1.5
		var closed := poly + PackedVector2Array([poly[0]])
		draw_polyline(closed, outline, width)

		# When something is selected, ring the legal targets so moves are discoverable.
		if _selected != -1 and id != _selected and _may_go(_selected, id):
			draw_polyline(closed, Color(1.0, 0.95, 0.4, 0.85), 2.5)

		var label: Vector2 = p["label"]
		var title: String = str(p["name"])
		draw_string(font, label - Vector2(title.length() * 3.2, 6), title,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.95))
		# Army count comes from the live state, not the static map data (which keeps
		# the starting values), so it reflects moves and combat.
		var army: String = army_text(known, not CampaignBattle.real_time)
		var half: float = font.get_string_size(army, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x / 2.0
		draw_string(font, label + Vector2(-half, 16), army,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 0.85))
		# What country a battle there would be fought in.
		if p.has("country"):
			var country: String = Country.display_name(str(p["country"]))
			draw_string(font, label + Vector2(-country.length() * 2.8, 32), country,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))
		if _state.food.on:
			var food: String = FoodNews.of_a_province(_state, id)
			draw_string(font, label + Vector2(-food.length() * 2.8, 46), food,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.9, 0.55))
	for river in _map.get("rivers", []):
		_draw_river(river["name"], river["course"])
	if _selected != -1:
		FoodNews.draw_supply(self, _state, _selected, _geo.centre)
	for column: Dictionary in _state.marches:
		if _is_in_sight(column):
			MarchNews.draw(self, column, colors[column["faction"]], _geo.centre)


## Whether the player sees `column`: with the fog of war on, his own, and one that leaves or nears a
## province in his sight.
func _is_in_sight(column: Dictionary) -> bool:
	return not Settings.fog_of_war or column["faction"] == PLAYER_FACTION \
			or CampaignSightRef.sees(_state, PLAYER_FACTION, column["from"]) \
			or CampaignSightRef.sees(_state, PLAYER_FACTION, column["to"])


## The colour of a province as `known` (CampaignSight.of): its owner's, dulled toward `unseen` by
## `dulled` where that is only a memory, or `unseen` itself where nobody knows whose it is.
static func known_color(known: Dictionary, colors: Array, unseen := Color(0.34, 0.35, 0.37),
		dulled: float = 0.6) -> Color:
	var owner: int = known["owner"]
	if owner == CampaignSightRef.NOBODY:
		return unseen
	var base: Color = colors[owner] if owner < colors.size() else Color.GRAY
	return base.lerp(unseen, dulled) if known["seen"] == CampaignSightRef.Seen.BEFORE else base


## The army in a province as `known`: its strength, and the turn it was seen in where that is over
## (or, where there are no turns, that it is).
static func army_text(known: Dictionary, by_turns: bool = true) -> String:
	match known["seen"]:
		CampaignSightRef.Seen.NEVER:
			return "⚔ ?"
		CampaignSightRef.Seen.BEFORE:
			return "⚔ %d (turn %d)" % [known["army"], known["turn"]] if by_turns else "⚔ %d (earlier)" % known["army"]
	return "⚔ %d" % known["army"]


## The two ends of the longest straight reach of `points`, the left one first, so that a name along it reads
## from left to right.
static func longest_reach(points: PackedVector2Array) -> Array:
	var longest: int = 0
	for i in range(points.size() - 1):
		if points[i].distance_to(points[i + 1]) > points[longest].distance_to(points[longest + 1]):
			longest = i
	var ends: Array = [points[longest], points[longest + 1]]
	if ends[1].x < ends[0].x:
		ends.reverse()
	return ends


## A river between provinces, with its name along its longest reach. An army that attacks over it meets it
## in the battle.
func _draw_river(title: String, course: Array, colour := Color(0.45, 0.75, 1.0), width := 5.0,
		font_size := 12) -> void:
	var points := PackedVector2Array()
	for at in course:
		points.append(Vector2(at[0], at[1]))
	draw_polyline(points, colour, width, true)
	var reach: Array = longest_reach(points)
	var way: Vector2 = reach[1] - reach[0]
	var font := ThemeDB.fallback_font
	var long: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_set_transform((reach[0] + reach[1]) * 0.5, way.angle())
	var at := Vector2(-long * 0.5, font_size * 0.35)
	draw_string_outline(font, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, font_size / 2, Color(0.1, 0.2, 0.3))
	draw_string(font, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
	draw_set_transform(Vector2.ZERO)
