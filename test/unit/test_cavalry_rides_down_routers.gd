extends GutTest
## Horse rides down broken foot. A routed infantry regiment runs at its flee pace
## (Unit.flee_speed: its sprint times GaitLimits.FLEE_SPEED_MULTIPLIER), faster than its own
## sprint. Cavalry in a pursuit stance closing on it from beyond the sprint window
## (Unit.SPRINT_START_DISTANCE) used to come on at the horse's trot (jog_speed), slower than
## the runners, so the gap only grew. It now canters (Unit.canter_speed, the loadout's
## canter_mps) and catches a unit that keeps running.
##
## Staged in the cycle-charge stance with the quarry set directly as target_enemy and no
## attack order (current_order stays null): its riders keep their places in the squadron, so
## they close at the regiment's own gait. (In the chase and sweep stances each rider already
## rides his own runner down, and so does a rider under an explicit attack order within sight,
## SoldierPursuitStep via SoldierTakeUp, which catches them whatever the regiment's gait: issue
## a real attack order here and the test stops measuring the regiment's gait.)

const Perception = preload("res://scripts/Perception.gd")

## Ticks the runners get to break and get going before the horse is set on them: their lead
## is then past the sprint window, so the chase is decided by the pursuit gait alone.
const HEAD_START: int = 120
## Ticks the chase may take. The runners' lead at the start is about 400 wu and the canter
## gains about 16 wu/s on them (Cavalry 6.0 m/s against Infantry 4.0 m/s x 1.3), so it reaches
## the sprint window in about 12 s (720 ticks); the budget is twice that.
const CHASE_BUDGET: int = 1500
## World units past the sprint window a pace is read at, so the trot or canter is measured
## before the regiment's sprint arm (inside the window) can lift its speed.
const SPRINT_WINDOW_MARGIN: float = 20.0


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.forced_seed = -1


func _units(battle: Node) -> Array:
	var out: Array = []
	for g in ["units", "routers"]:
		for n in get_tree().get_nodes_in_group(g):
			if n is Unit and battle.is_ancestor_of(n) and not out.has(n):
				out.append(n)
	return out


## Whether a rider of `cav` stands within reach of a man of `inf`.
func _caught(cav: Unit, inf: Unit) -> bool:
	var reach: float = maxf(cav.soldier_reach(), inf.soldier_reach())
	for p in cav._sim_soldier_pos:
		for q in inf._sim_soldier_pos:
			if p.distance_squared_to(q) <= reach * reach:
				return true
	return false


## Stage cavalry 300 wu behind an infantry regiment, toward its own side of the field, break
## the infantry for good (it runs until caught or off the field), give it HEAD_START ticks,
## then set the cavalry on it in the cycle-charge stance. `trot_only` takes the canter away. Returns
## whether a rider reached a runner within CHASE_BUDGET ticks.
func _chase(trot_only: bool) -> bool:
	Replay.forced_seed = 12345
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 600, "y": 200, "count": 24, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": 600, "y": 500, "count": 40, "facing": [0, 1]},
	]
	add_child_autofree(battle)
	var cav: Unit = null
	var inf: Unit = null
	for u in _units(battle):
		if u.team == 0:
			cav = u
		else:
			inf = u
	assert_not_null(cav, "the cavalry is on the field")
	assert_not_null(inf, "and the infantry")
	if cav == null or inf == null:
		return false
	if trot_only:
		cav.canter_speed = 0.0
	inf._rout()
	inf._shatter()
	var start: int = battle.current_tick() + HEAD_START
	while battle.current_tick() < start:
		await get_tree().physics_frame
	assert_gt(cav.position.distance_to(inf.position), Unit.SPRINT_START_DISTANCE,
			"the runners' lead is past the sprint window when the chase begins")
	cav.order_mode = Unit.ORDER_CYCLE_CHARGE
	cav.target_enemy = inf
	var deadline: int = battle.current_tick() + CHASE_BUDGET
	while battle.current_tick() < deadline:
		await get_tree().physics_frame
		if not is_instance_valid(inf) or not is_instance_valid(cav):
			return false
		assert_eq(inf.state, Unit.State.ROUTING, "the runners never stop running")
		if inf.state != Unit.State.ROUTING:
			return false
		if _caught(cav, inf):
			return true
	return false


## Spawn a Cavalry(24) and an Infantry(40) block `gap` wu apart on a flat field with both
## teams under script control, the infantry facing away. Returns [battle, cav, inf].
func _stage(gap: float) -> Array:
	Replay.forced_seed = 12345
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 600, "y": 200, "count": 24, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": 600, "y": 200 + gap, "count": 40, "facing": [0, 1]},
	]
	add_child_autofree(battle)
	var cav: Unit = null
	var inf: Unit = null
	for u in _units(battle):
		if u.team == 0:
			cav = u
		else:
			inf = u
	return [battle, cav, inf]


## The cavalry's fastest regiment pace over `ticks` ticks while its men stay past the sprint
## window from the men of `inf` (0 if it never moved there).
func _pace_past_sprint_window(battle: Node, cav: Unit, inf: Unit, ticks: int) -> float:
	var fastest: float = 0.0
	var deadline: int = battle.current_tick() + ticks
	while battle.current_tick() < deadline:
		await get_tree().physics_frame
		if not is_instance_valid(inf) or not is_instance_valid(cav):
			break
		if not ManReach.any_within(cav, inf, Unit.SPRINT_START_DISTANCE + SPRINT_WINDOW_MARGIN):
			fastest = maxf(fastest, cav.current_speed)
	return fastest


func test_loadout_gives_cavalry_a_canter_between_its_trot_and_its_charge() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	var loadout: Array = battle._default_loadout()
	for d in loadout:
		assert_true(not d["cav"] or d.has("canter_mps"), "every cavalry entry carries a canter")
	# The canter must outrun every foot type in flight, not only the infantry: a routed
	# block runs at its sprint times the flee multiplier (Unit.flee_speed).
	for horse in loadout:
		if not horse["cav"]:
			continue
		for foot in loadout:
			if foot["cav"]:
				continue
			var flee_mps: float = foot["sprint_mps"] * GaitLimits.FLEE_SPEED_MULTIPLIER
			assert_gt(horse["canter_mps"], flee_mps,
					"%s canter outruns routed %s" % [horse["name"], foot["name"]])
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 600, "y": 200, "count": 24},
		{"team": 1, "type": "Infantry", "x": 600, "y": 500, "count": 40},
	]
	add_child_autofree(battle)
	var cav: Unit = null
	var inf: Unit = null
	for u in _units(battle):
		if u.team == 0:
			cav = u
		else:
			inf = u
	assert_gt(cav.canter_speed, cav.jog_speed, "the canter is faster than the trot")
	assert_lt(cav.canter_speed, cav.move_speed, "and slower than the charge")
	assert_gt(cav.canter_speed, inf.flee_speed(), "and outruns men running for their lives")
	assert_gt(inf.flee_speed(), cav.jog_speed, "which the trot does not")
	assert_eq(inf.canter_speed, 0.0, "foot has no canter")


func test_cavalry_in_a_pursuit_stance_rides_down_a_unit_that_keeps_running() -> void:
	assert_true(await _chase(false), "the horse reaches the runners before they leave the field")


func test_without_a_canter_the_trot_never_closes() -> void:
	# The negative control: the same chase at the trot does not catch them.
	assert_false(await _chase(true), "a trot is slower than men in flight")


func test_a_pursuit_stance_against_a_formed_target_keeps_the_trot() -> void:
	# The canter is for men in flight; a pursuit stance closing on a formed block from
	# beyond the sprint window still comes on at the trot.
	var staged: Array = _stage(600.0)
	var battle: Node = staged[0]
	var cav: Unit = staged[1]
	var inf: Unit = staged[2]
	cav.order_mode = Unit.ORDER_CYCLE_CHARGE
	cav.target_enemy = inf
	var fastest: float = await _pace_past_sprint_window(battle, cav, inf, 300)
	assert_gt(fastest, cav.walk_speed, "the horse closes faster than a walk")
	assert_lt(fastest, cav.jog_speed + Unit.ARRIVE_SPEED_EPSILON, "but no faster than its trot")


## Stage cavalry against a routed infantry block `gap` wu off, past the sprint window, and
## return the regiment's fastest speed over 240 ticks while the gap stays past the window,
## whether the ladder ever read the quarry as routing, and the cavalry's own walk and trot.
## `auto_acquired`: the chase stance with no attack order and the detection range lengthened
## to 400 wu, so the cavalry picks the quarry itself (target_enemy stays null); otherwise the
## cycle-charge stance with the quarry committed as target_enemy. `trot_only` takes the canter
## away. `fog` lets fog of war act in the run (the session setting must be on too).
## The battle is freed before returning so a second run starts on its own field.
func _pursuit_pace(gap: float, auto_acquired: bool, trot_only: bool,
		fog: bool = false) -> Dictionary:
	var staged: Array = _stage(gap)
	var battle: Node = staged[0]
	if fog:
		# Battle never fogs a battle whose teams are all script-controlled.
		battle.all_teams_control = false
		Perception.record_contacts(battle._fog_contacts, [staged[2]], {staged[2].uid: true}, 0)   # seen once
	var cav: Unit = staged[1]
	var inf: Unit = staged[2]
	assert_not_null(cav, "the cavalry is on the field")
	assert_not_null(inf, "and the infantry")
	if cav == null or inf == null:
		return {"routing": false, "fastest": 0.0, "walk": 0.0, "jog": 0.0}
	var walk: float = cav.walk_speed
	var jog: float = cav.jog_speed
	if trot_only:
		cav.canter_speed = 0.0
	inf._rout()
	inf._shatter()
	if auto_acquired:
		cav.detection_range = 400.0
		cav.order_mode = Unit.ORDER_CHASE
		cav.target_enemy = null
	else:
		cav.order_mode = Unit.ORDER_CYCLE_CHARGE
		cav.target_enemy = inf
	var seen_routing := false
	var fastest: float = 0.0
	var deadline: int = battle.current_tick() + 240
	while battle.current_tick() < deadline:
		await get_tree().physics_frame
		if not is_instance_valid(inf) or not is_instance_valid(cav):
			break
		if cav.position.distance_to(inf.position) \
				<= Unit.SPRINT_START_DISTANCE + SPRINT_WINDOW_MARGIN:
			break
		if auto_acquired and cav.target_enemy != null:
			continue
		seen_routing = seen_routing or cav._target_routing()
		fastest = maxf(fastest, cav.current_speed)
	battle.queue_free()
	await get_tree().physics_frame
	return {"routing": seen_routing, "fastest": fastest, "walk": walk, "jog": jog}


func test_an_auto_acquired_routed_quarry_draws_the_canter() -> void:
	# The pace ladder must see a self-picked quarry is routing, so the regiment aims for
	# the canter rather than the trot. In the chase stance each rider also runs his own man
	# down (SoldierPursuitStep), which moves the regiment whatever its gait, so the speed
	# is checked against the same chase with the canter taken away.
	var with_canter: Dictionary = await _pursuit_pace(300.0, true, false)
	assert_true(with_canter["routing"], "the ladder reads the auto-acquired quarry as routing")
	var trot: float = with_canter["jog"]
	assert_gt(with_canter["fastest"], trot + Unit.ARRIVE_SPEED_EPSILON,
			"and the horse comes on faster than its trot")
	var trot_only: Dictionary = await _pursuit_pace(300.0, true, true)
	assert_true(trot_only["routing"], "the control reads the quarry as routing too")
	assert_gt(trot_only["fastest"], trot_only["walk"], "and it does move, at a pursuit pace")
	assert_lt(trot_only["fastest"], trot + Unit.ARRIVE_SPEED_EPSILON,
			"which the same chase with no canter does not")


func test_an_unseen_rout_does_not_draw_the_canter() -> void:
	# Under fog of war a quarry that slips out of sight is looked for where he was last seen
	# (SoughtFoe). His rout must not show in the horse's pace until the horse's side sees it,
	# or the canter is a tell.
	# The same chase with fog off canters (the control that the staging reaches the canter).
	var open: Dictionary = await _pursuit_pace(600.0, false, false)
	assert_true(open["routing"], "with fog off the committed quarry reads as routing")
	var trot: float = open["jog"]
	assert_gt(open["fastest"], trot + Unit.ARRIVE_SPEED_EPSILON, "and the horse canters")
	Settings.set_fog_of_war_session(true)
	var fogged: Dictionary = await _pursuit_pace(600.0, false, false, true)
	assert_false(fogged["routing"], "with fog on an unseen router is not read as routing")
	assert_gt(fogged["fastest"], fogged["walk"], "the horse still presses the pursuit")
	assert_lt(fogged["fastest"], trot + Unit.ARRIVE_SPEED_EPSILON, "but only at its trot")


func test_snapshot_carries_the_canter() -> void:
	var staged: Array = _stage(600.0)
	var cav: Unit = staged[1]
	var canter: float = cav.canter_speed
	var snap: Dictionary = cav.to_snapshot_dict()
	assert_eq(snap.get("canter_speed"), canter, "the snapshot records the canter")
	var old: Dictionary = snap.duplicate()
	old.erase("canter_speed")
	cav.apply_snapshot_dict(old)
	assert_eq(cav.canter_speed, 0.0, "a snapshot from before the canter restores none")
	cav.apply_snapshot_dict(snap)
	assert_eq(cav.canter_speed, canter, "and a current one restores it")


func test_the_canter_bills_stamina_as_a_jog() -> void:
	# StaminaFlow bills by speed, with band edges halfway between paces; the canter sits
	# on the jog/sprint midpoint, which bills as a jog (docs/SPEED_VERIFICATION.md). A
	# faster canter would bill as a sprint: this pins the choice.
	var staged: Array = _stage(600.0)
	var cav: Unit = staged[1]
	var band: int = StaminaFlow.band_for_speed(cav.canter_speed, cav.walk_speed, cav.jog_speed,
			cav.move_speed, Unit.ARRIVE_SPEED_EPSILON)
	assert_eq(band, Unit.GAIT_JOG, "a canter drains stamina at the jog rate")
