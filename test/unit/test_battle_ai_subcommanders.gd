extends GutTest
## Battle AI phase 2 (docs/battle-ai-design.md), live-battle integration: a subcommander's
## directives (mutual support, line integrity, flank coverage) must reach team-1 units as
## real queue orders through the same single apply site phase 1 already uses -- and the
## same seed must replay to the same directives (the design's determinism contract,
## extended one level up the chain from test_battle_ai_leaders.gd's own phase-1 check).
## Instantiates the real Battle scene and steps it tick by tick, matching that file's
## pattern rather than asserting against an isolated unit.

## Battle.AI_PERIOD -- _run_enemy_ai() fires on every tick where `tick % AI_PERIOD == 0`,
## which includes tick 0 itself: the very FIRST AI decision happens at tick 0, before any
## unit's own _physics_process has run even once (Battle._physics_process runs _run_enemy_ai()
## ahead of the Units' own _physics_process -- see _spawn_support_scenario's comment below for
## why that matters). AI_PERIOD is the spacing between decisions, not an offset to the first one.
const AI_PERIOD: int = 60

## Empirically verified (tools/demo/dump-state.sh against the showcase seed's default 5v5
## battle, no scenario override -- see .claude/skills/sparta-demos/SKILL.md's "verify before
## claiming" convention): the *replay-determinism* check below covers this many ticks of the
## default battle. Left wide so the determinism comparison is meaningful, independent of
## whether any SUPPORT directive happens to fire along the way.
const SUPPORT_BY_TICK: int = 600

## The scenario below runs on this fixed seed rather than a random one, so a failure is
## reproducible instead of being a fresh draw every run. Battle picks a random seed unless
## `Replay.forced_seed` is set before it enters the tree, and this scenario used to leave it
## random. The fire tick no longer depends on it: the test kills the ally's token foe itself
## (see _spawn_support_scenario).
const SUPPORT_SCENARIO_SEED: int = 12345

## How long to give the dedicated SUPPORT-order scenario below to reach a real SUPPORT order.
## The directive fires at the first AI tick after the ally's throwaway foe dies, with the ward
## already FIGHTING from its spawn contact: tick 61, so 180 leaves two whole AI periods of
## margin. It is deliberately tight: a wide window is what let the old scenario's race pass
## most of the time instead of failing loudly, so a regression back to that shape should turn
## this red rather than merely slow it down.
## Narrow this if the fire tick moves; do not widen it to chase a failure, which is what the
## previous 120 -> 360 -> 600 sequence did without ever converging.
const SUPPORT_SCENARIO_TICK_WINDOW: int = 180


func after_each() -> void:
	Replay.forced_seed = -1


## Scoped to the battle passed in, not to the whole "units" group. The parameter was already
## in the signature and simply unused, so the function's name and arguments claimed a scoping
## it did not do -- this makes them true. No caller currently keeps two battles alive at once
## (the determinism test below runs two, but frees the first before instantiating the second),
## so this is hardening rather than a bug fix; a group-wide query would report a foreign
## unit's order as this battle's the moment one did.
func _team1_units(battle: Node) -> Array:
	var out: Array = []
	for node in get_tree().get_nodes_in_group("units"):
		var u := node as Unit
		if u != null and u.team == 1 and battle.is_ancestor_of(u):
			out.append(u)
	return out


## Staged, not the default 5v5 line spawn: UnitLeader.decide's own "a subcommander directive
## must never interrupt a unit already chasing a live target" guard (docs/battle-ai-design.md
## phase 2's own priority rule) means the default matchup can no longer demonstrate a
## mutual-support directive reaching a real order -- every team-1 unit picks up a live ATTACK
## order against a real enemy on the very first AI tick, so none of them is ever "available"
## for Subcommander to redirect. That first AI tick is tick 0 itself, not FIRST_AI_TICK's
## naming suggests: Battle._physics_process runs _run_enemy_ai() (tick % AI_PERIOD == 0, true
## at tick 0) BEFORE the Units' own _physics_process, so no unit can already be FIGHTING via
## reactive contact by the time the very first AI decision is made -- a unit spawned already
## overlapping its enemy still gets an explicit ATTACK order at tick 0, same as any other
## idle unit. The only way a team-1 unit stops being "chasing a live target" after that is
## for its OWN target to die. So this scenario pairs `ward` against a full-strength enemy it
## fights for a long time, and `ally` against a token 1-soldier enemy, which the test kills on
## the first tick the ally reads FIGHTING against him -- freeing `ally`
## (UnitLeader.is_chasing_live_target reads false once its target is dead, and the ally leaves
## FIGHTING, which Subcommander._is_available requires) while `ward` is still fighting, so the
## next AI tick's mutual-support directive can claim it. The ally cavalry is a shallow 10-horse
## troop: an 80-horse squadron's facing-front sits a mounted rank-pitch past a 70-wu spawn gap,
## so its first rank would find nobody in weapon reach. Ten horses (three ranks) put that front
## on the token, so the ally reads FIGHTING against him (tick 19 on every seed measured below).
##
## `ward` and its foe spawn IN CONTACT, so the ward is already FIGHTING by that AI tick, and it
## is worth spelling out because the obvious-looking wider gap does not work. Both halves of
## _mutual_support_directives' precondition have to hold on the SAME AI tick: the ward must
## already be FIGHTING, and the ally must not be chasing a live target.
## The ally is free for exactly one AI tick -- the first after its throwaway foe dies --
## because UnitLeader's own fallback hands it an ATTACK on the nearest living enemy at INF
## range the moment no directive claims it, and it stays unavailable from then on. So if the
## ward has not closed the distance and engaged by that tick, that one opening is missed,
## and the directive can only fire much later, once combat morale happens to push the ward's
## foe into ROUTING and frees the ally again. That last step is a combat race, and it was the
## entire source of this test's flakiness: with the ward's foe spawned a march away (y=480) the fire
## tick ranged over 301, 361, 481, 541, 601, 661 and 781 across seeds 1..30. The loop below
## polls one tick past its bound (it tests current_tick() BEFORE the await), so a 600-tick
## window really admits a fire at 601, and 4 of those 30 draws -- the three at 661 and the one
## at 781 -- still missed it. Spawning the ward in contact removes that race. The ward's foe at
## y=515 sits mid-band: when this was staged, its behaviour was identical from about y=495 to
## y=535 and reverted to the old race by y=480.
##
## The ally and its token foe stand at x=940, not nearer the ward. The fight is decided off the
## men (Unit.in_melee_contact), so at x=900 the ally's riders stood within reach of the ward's
## foe's end file the tick the token died, and the ally fought that foe on its own: never free,
## it never took the directive. At x=940 it stays clear of the ward's foe and is still within
## SUPPORT_CALL_RANGE of the ward.
##
## The token used to die in the fight, and that made a second race. Once the ally's men and
## the token's resist body to body (Unit._separate reads the men), the riders reached him on a
## cadence that varied with the seed, so the fire tick moved in whole AI periods: at y=480,
## with seeds 12345 and 1 to 9 run one after another in one process, 241 on seed 12345 and
## anywhere from 121 to none on the rest. It also varied with the battles run earlier in the
## same process: at y=490, seed 2 fired at 61 in a process of its own but never after seed
## 12345. That leak predates this staging.
## TODO(#2094): a battle plays out differently after any earlier battle in the same process, the
## same seed included.
## So the test kills the token itself, as a real combat death is (HP zero, then
## SoldierMelee.reap), on the first tick the ally reads FIGHTING: the ally then leaves FIGHTING
## (IDLE the next tick) and the order fired at tick 61 on all ten seeds, run one after another
## in one process. The test prints its fire tick, so the suite's log records it.
##
## See also demos/inputs/subcommander-mutual-support.json, the website demo built on this same
## scenario shape.
func _spawn_support_scenario() -> Node:
	# Fixed seed: see SUPPORT_SCENARIO_SEED. Must be set before the battle enters the tree,
	# since Battle._ready is what consumes it.
	Replay.forced_seed = SUPPORT_SCENARIO_SEED
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	# Staged at Tight explicitly: the in-contact spawn bands documented above were
	# measured at the old 0.45 m default pitch, which Tight still is. The default
	# (Normal) doubled to pyknosis, which reshapes block depth enough to reopen
	# the combat race this staging was specifically calibrated to remove.
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 750, "y": 515,
			"formation": Unit.FORMATION_TIGHT},                             # ward's foe: in contact
		{"team": 0, "type": "Infantry", "x": 940, "y": 480, "count": 1,
			"formation": Unit.FORMATION_TIGHT},                             # ally's foe (token)
		{"team": 1, "type": "Infantry", "x": 750, "y": 550,
			"formation": Unit.FORMATION_TIGHT},                             # `ward`: fighting from tick 0
		{"team": 1, "type": "Cavalry", "x": 940, "y": 550, "count": 10,
			"formation": Unit.FORMATION_TIGHT},                             # `ally`
	]
	add_child_autofree(battle)
	return battle


## The unit of `team` staged at x=940: the token (team 0) or the ally (team 1).
func _staged_at_x940(battle: Node, team: int) -> Unit:
	for node in get_tree().get_nodes_in_group("units"):
		var u := node as Unit
		if u != null and u.team == team and battle.is_ancestor_of(u) and u.position.x > 850.0:
			return u
	return null


func test_a_subcommander_directive_reaches_a_team1_unit_as_a_support_order() -> void:
	var battle: Node = _spawn_support_scenario()
	var token: Unit = _staged_at_x940(battle, 0)
	var ally: Unit = _staged_at_x940(battle, 1)
	assert_not_null(token, "the scenario stages the ally's token foe")
	assert_not_null(ally, "the scenario stages the ally")
	if token == null or ally == null:
		return

	var killed := false
	var saw_support := false
	while battle.current_tick() <= SUPPORT_SCENARIO_TICK_WINDOW and not saw_support:
		await get_tree().physics_frame
		# Killed outright, as a real combat death is (HP zero, then SoldierMelee.reap), on the
		# first tick the ally fights him, so the ally has to leave FIGHTING to be free.
		if not killed and ally.state == Unit.State.FIGHTING:
			killed = true
			# The ally's first blow may have killed him already: then there is no one to kill.
			if is_instance_valid(token) and not token._sim_soldier_hp.is_empty():
				token._sim_soldier_hp[0] = 0.0
				SoldierMelee.reap(token, null)
		for node in _team1_units(battle):
			var u: Unit = node
			if u.current_order != null and u.current_order.type == Order.Type.SUPPORT:
				saw_support = true
				break

	if saw_support:
		print("[subcommander support] SUPPORT order seen at tick %d" % battle.current_tick())
	assert_true(saw_support,
		("by tick %d a subcommander's mutual-support directive has reached some team-1 "
			+ "unit as a real SUPPORT order (docs/battle-ai-design.md phase 2)")
			% SUPPORT_SCENARIO_TICK_WINDOW)


## A reserve deeper than it is wide, sent to cover a flank by the subcommander's own directive and its
## leader's own order, stands when its march is done with no man on the flank unit's ground. `from` is
## where it starts, facing as the flank unit at (900, 700) does.
func _assert_a_deep_reserve_stands_clear(from: Vector2, what: String) -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true   # nobody thinks for either side: the orders are given below
	battle.scenario = [
		{"team": 1, "type": "Infantry", "x": 900, "y": 700, "count": 60, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": from.x, "y": from.y, "count": 120, "frontage": 6, "facing": [0, 1]},
	]
	add_child_autofree(battle)
	await get_tree().physics_frame
	var ours: Array = _team1_units(battle)
	ours.sort_custom(func(a: Unit, b: Unit) -> bool: return a.soldiers < b.soldiers)
	var flank: Unit = ours[0]
	var reserve: Unit = ours[1]
	var foe: Unit = autofree(Unit.new())   # the commander sees him; he never fights
	foe.team = 0
	foe.position = flank.position + Vector2(-200, 100)
	var sent := false
	var stands := false
	for tick in range(40 * 60):
		if tick % AI_PERIOD == 0:
			var directives: Dictionary = {}
			Subcommander._cover_one_flank(flank, Vector2.LEFT, ours, ours + [foe], 1, directives)
			var cmd: Dictionary = UnitLeader.decide(reserve, ours, directives.get(reserve.uid, {}))
			if not cmd.is_empty():
				battle._apply_order_cmd(cmd, false)
				sent = true
			elif sent and reserve.current_order == null:
				stands = true
				break
		await get_tree().physics_frame
	assert_true(stands, "%s: it is sent, gets there and is not sent again" % what)
	var half: Vector2 = flank._formation_local_half_extents() + Vector2.ONE * flank.soldier_body_radius()
	var ground := Transform2D(flank.soldier_block_world_angle(), flank.position)
	var on_it: int = 0
	for man in reserve._sim_soldier_pos:
		on_it += int(Rect2(-half, 2.0 * half).has_point(man * ground))
	assert_eq(on_it, 0, "%s: none of its men stands on the flank unit's ground" % what)


func test_a_deep_reserve_marching_aslant_stands_clear_of_the_flank_unit() -> void:
	await _assert_a_deep_reserve_stands_clear(Vector2(300, 450), "it ends turned the way it came")


func test_a_deep_reserve_going_by_the_file_march_stands_clear_of_the_flank_unit() -> void:
	await _assert_a_deep_reserve_stands_clear(Vector2(300, 700), "it turns back to its front")


## A block going by the file march reads the way its ranks will run when it stands at its mark as the
## way they ran before it turned: it turns back to its front there (Unit.ranks_on_arrival). So it does
## from the quarter-turn on, before it has stepped off as much as on the march.
func test_a_block_on_the_file_march_reads_its_ranks_as_they_will_stand() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = [{"team": 1, "type": "Infantry", "x": 300, "y": 700, "count": 60, "facing": [0, 1]}]
	add_child_autofree(battle)
	await get_tree().physics_frame
	var u: Unit = _team1_units(battle)[0]
	var before: float = u.soldier_block_world_angle()
	battle.enqueue_order([u.uid], Vector2(900, 700), -1)
	var turning: int = 0
	var marching: int = 0
	for _t in range(30 * 60):
		await get_tree().physics_frame
		if u.current_order == null:
			break
		if u.current_order.pivot_return_angle == 0.0:
			continue
		turning += int(not u.has_move_target)
		marching += int(u.has_move_target)
		var ranks: float = u.ranks_on_arrival(u.current_order.target_pos, true)
		assert_almost_eq(absf(sin(ranks - before)), 0.0, 0.001,
				"its ranks will run as they did before it turned (tick %d)" % _t)
	assert_gt(turning, 0, "precondition: it quarter-turned before it stepped off")
	assert_gt(marching, 0, "precondition: and went by the file march")


func test_subcommander_directives_replay_identically_on_the_same_seed() -> void:
	# Two independent live runs of the same seed must reach the same AI order on the same
	# unit at the same tick -- including any order shaped by a subcommander directive, not
	# just phase 1's own repertoire. Compares current_order.describe() + target_uid per
	# team-1 uid, mirroring test_battle_ai_leaders.gd's own determinism check.
	Replay.forced_seed = 12345
	var first: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(first)
	while first.current_tick() <= SUPPORT_BY_TICK:
		await get_tree().physics_frame
	var snapshot_a: Dictionary = {}
	for node in _team1_units(first):
		var u: Unit = node
		snapshot_a[u.uid] = _order_signature(u)
	first.free()
	await get_tree().physics_frame

	Replay.forced_seed = 12345
	var second: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(second)
	while second.current_tick() <= SUPPORT_BY_TICK:
		await get_tree().physics_frame
	var snapshot_b: Dictionary = {}
	for node in _team1_units(second):
		var u: Unit = node
		snapshot_b[u.uid] = _order_signature(u)

	assert_eq(snapshot_a, snapshot_b,
		("same seed -> identical AI order (subcommander-directed or not) per unit at the "
			+ "same tick (determinism contract)"))


func _order_signature(u: Unit) -> String:
	if u.current_order == null:
		return "NONE"
	var target: int = u.current_order.target_uid
	return "%s:%d" % [u.current_order.describe(), target]
