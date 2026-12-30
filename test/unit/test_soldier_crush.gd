extends GutTest
## Crush damage (SoldierCrush): a man pressed by bodies or rock is harmed by the load on his own
## body, more the harder and longer, and under a deep press dies in the times the crowd-safety
## record gives (Hopkins et al. 1993: about 15 s under 6227 N, 4 to 6 minutes under 1112 N).

const PressCrowd = preload("res://test/helpers/press_crowd.gd")
const DELTA := PressCrowd.DELTA
const R := PressCrowd.R
const TOUCH := PressCrowd.TOUCH
const ACCEL := PressCrowd.ACCEL
const PACE := PressCrowd.PACE
const HEALTH := 110.0     # a foot soldier's full health (SoldierCombat.combat_profile)
## The span of the two cited fatal cases: the quickest (15 s) to the slowest (6 minutes).
const QUICKEST_S := 15.0
const SLOWEST_S := 360.0


func before_each() -> void:
	SoldierCrush.reset()


func after_each() -> void:
	SoldierCrush.reset()


## Seconds of ticking `men` (with `rocks`) until crush kills man `who`; INF if not by `limit_s`.
func _time_to_die(men: Array, who: int, limit_s: float, rocks: Array[Rect2] = []) -> float:
	var hp: float = HEALTH
	var t: float = 0.0
	while t < limit_s:
		var c := PressCrowd.tick(men, rocks)
		t += DELTA
		hp -= SoldierCrush.harm(c.compression[who], DELTA, HEALTH)
		if hp <= 0.0:
			return t
	return INF


func test_the_cited_cases_kill_in_their_cited_times() -> void:
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 15.0, 1e-3, "6227 N kills in about 15 s")
	var light: float = SoldierCrush.time_to_kill(1112.0)
	assert_between(light, 240.0, 360.0, "1112 N kills in 4 to 6 minutes")
	assert_eq(SoldierCrush.time_to_kill(0.0), INF, "no load does no harm")
	var k: float = log(300.0 / 15.0) / log(6227.0 / 1112.0)
	for f in [1.0, 120.0, 623.0, 800.0, 801.0, 3000.0]:
		assert_almost_eq(SoldierCrush.time_to_kill(f), 300.0 * pow(1112.0 / f, k),
				1e-4 * SoldierCrush.time_to_kill(f), "%.0f N kills by the one fitted law, cut off nowhere" % f)


func test_every_figure_is_configurable() -> void:
	SoldierCrush.light_time_s = 60.0
	assert_almost_eq(SoldierCrush.time_to_kill(1112.0), 60.0, 1e-3, "the lighter case moves")
	SoldierCrush.heavy_time_s = 5.0
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 5.0, 1e-3, "the heavier case moves")
	SoldierCrush.reset()
	SoldierCrush.light_load_n = 2000.0
	assert_almost_eq(SoldierCrush.time_to_kill(2000.0), 300.0, 1e-3, "the lighter load moves")
	SoldierCrush.heavy_load_n = 8000.0
	assert_almost_eq(SoldierCrush.time_to_kill(8000.0), 15.0, 1e-3, "the heavier load moves")
	SoldierCrush.chest_share = 1.0
	assert_almost_eq(SoldierCrush.load_n(10.0), 10.0 * SoldierCrush.NEWTONS_PER_UNIT, 1e-3,
			"and so does the share of compression on the chest")
	SoldierCrush.reset()
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 15.0, 1e-3, "reset puts the defaults back")


## Ordinary contact: a block standing touching presses nobody; a man holding his ground against one
## comrade's push (about 120 N of legs) is harmed by slivers, an hour of it costing little.
func test_ordinary_contact_harms_by_slivers() -> void:
	var block := []
	for k in range(9):
		block.append(PressCrowd.Man.new(Vector2(float(k % 3), float(k / 3)) * (TOUCH - 1e-5)))
	var pair := [PressCrowd.Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false), PressCrowd.Man.new(Vector2(0, 0))]
	var c: Array = []
	for _t in range(600):
		c = [PressCrowd.tick(block), PressCrowd.tick(pair)]
	assert_eq(c[0].compression.count(0.0), 9, "the block standing touching presses nobody")
	assert_lte(SoldierCrush.load_n(c[1].compression[1]), ACCEL * SoldierCrush.NEWTONS_PER_UNIT,
			"setup: one man's push loads the man he pushes with no more than his legs push")
	assert_lt(SoldierCrush.harm(c[1].compression[1], 3600.0, HEALTH), 0.1 * HEALTH,
			"an hour of one man's push costs the man he pushes under a tenth of his health")


func test_harm_grows_with_force_and_time() -> void:
	var base_c: float = 100.0 / (0.5 * SoldierCrush.NEWTONS_PER_UNIT)   # a load of 100 N
	var last: float = 0.0
	for mult in [0.1, 1.0, 1.5, 4.0, 16.0, 64.0]:
		var h: float = SoldierCrush.harm(base_c * mult, DELTA, HEALTH)
		assert_gt(h, last, "a harder press harms more (%.0f N)" % (100.0 * mult))
		last = h
	assert_almost_eq(SoldierCrush.harm(base_c * 2.0, 2.0 * DELTA, HEALTH), 2.0 * SoldierCrush.harm(
			base_c * 2.0, DELTA, HEALTH), 1e-6, "and twice as long harms twice as much")
	# A deeper file pinning a man to the rock kills him sooner.
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var shallow := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	shallow.append(PressCrowd.Man.new(Vector2(0, 0)))
	var deep := PressCrowd.file(15, Vector2(0, 0), Vector2(30, 0))
	deep.append(PressCrowd.Man.new(Vector2(0, 0)))
	var t_shallow: float = _time_to_die(shallow, 10, SLOWEST_S, rock)
	var t_deep: float = _time_to_die(deep, 15, SLOWEST_S, rock)
	assert_lt(t_deep, t_shallow, "fifteen men pinning him kill him sooner than ten")


# --- units --------------------------------------------------------------------------------------

func _unit(n: int, team: int, at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = n
	u.team = team
	add_child_autofree(u)
	u.position = at
	u.seed_sim_soldiers()
	return u


## Each man of a unit is harmed by the load on his own body, and a man it kills is laid out with
## his compression closed up with the rest of his arrays.
func test_harm_all_harms_each_man_by_his_own_load_and_lays_out_the_dead() -> void:
	var u := _unit(4, 0, Vector2.ZERO)
	assert_eq(u._sim_soldier_hp.size(), 4, "setup: four men")
	var before: PackedFloat32Array = u._sim_soldier_hp.duplicate()
	var max_health: float = u.combat_profile()["max_health"]
	var per_n: float = 1.0 / (SoldierCrush.chest_share * SoldierCrush.NEWTONS_PER_UNIT)
	# Loads of 0 N, 600 N, 6000 N and one lethal within a tick.
	u._sim_compression = PackedFloat32Array([0.0, 600.0 * per_n, 6000.0 * per_n, 1e9])
	SoldierCrush.harm_all([u] as Array[Unit], DELTA)
	assert_eq(u._sim_soldier_hp.size(), 3, "the man under the lethal load is laid out")
	assert_eq(u._sim_compression.size(), 3, "and his compression closes up with him")
	assert_eq(u._sim_soldier_hp[0], before[0], "a man nothing presses is not harmed")
	for k in [1, 2]:
		var lost: float = SoldierCrush.harm(u._sim_compression[k], DELTA, max_health)
		assert_gt(lost, 0.0, "man %d: a load harms him" % k)
		assert_almost_eq(u._sim_soldier_hp[k], before[k] - lost, 1e-4,
				"man %d loses what his load does in a tick" % k)


## The crush pass counts its work once for the pass: one check for every man it reads.
func test_harm_all_counts_one_crush_check_per_man() -> void:
	var units: Array[Unit] = [_unit(4, 0, Vector2.ZERO), _unit(3, 1, Vector2(200, 0))]
	for u in units:
		u._sim_compression.resize(u._sim_soldier_hp.size())
		u._sim_compression.fill(0.0)
	SimOps.enabled = true
	SimOps.reset()
	SoldierCrush.harm_all(units, DELTA)
	var tick: Dictionary = SimOps.take_tick()
	SimOps.enabled = false
	assert_eq(tick["crush_check"], 7, "one crush check for each of the seven men")


## The control for the rock: the file that pins a man to rock and kills him in the cited time
## (test_a_man_pinned_against_rock_by_a_file_dies_in_the_cited_time) drives him over open ground
## instead. He gives way, and in the span of the cited deaths crush kills nobody, him or any man
## of the file. The file comes to rest behind him, and its middle men bear a real standing press
## (about 720 N), so crush harms them, as a crowd pressed on flat ground is harmed.
# TODO(#2465): whether one standing man should stop the file at all, and so whether that press
# should form, is a question of motion, not of crush.
func test_the_same_file_with_no_rock_behind_him_kills_nobody() -> void:
	var men := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	var hp: Array[float] = []
	hp.resize(men.size())
	hp.fill(HEALTH)
	var t: float = 0.0
	while t < SLOWEST_S + 1.0:
		var c := PressCrowd.tick(men)
		t += DELTA
		for k in range(men.size()):
			hp[k] -= SoldierCrush.harm(c.compression[k], DELTA, HEALTH)
	assert_gt(men[10].pos.x, R, "setup: the man the file drives gives way")
	for k in range(men.size()):
		assert_gt(hp[k], 0.0, "man %d is not crushed to death with no rock behind him" % k)


## Every man of `u` has just stepped `by` this tick, to where he stands now.
func _stepped(u: Unit, by: Vector2) -> void:
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	for i in range(u._pos_at_step.size()):
		u._pos_at_step[i] -= by


## The body contact pass harms the men it presses: a block steps into a foe's; under harsh figures.
func test_the_body_contact_pass_harms_the_men_it_presses() -> void:
	var a := _unit(6, 0, Vector2(500, 500))
	var b := _unit(6, 1, Vector2(500, 500))
	_stepped(a, Vector2(2, 0))
	_stepped(b, Vector2.ZERO)
	PushBackUnits.resolve([a, b], DELTA)
	assert_eq(a._sim_soldier_hp.size() + b._sim_soldier_hp.size(), 12,
			"under the default figures one tick's shove kills nobody")
	SoldierCrush.light_time_s = 1e-4
	SoldierCrush.heavy_time_s = 1e-5
	_stepped(a, Vector2(2, 0))
	_stepped(b, Vector2.ZERO)
	PushBackUnits.resolve([a, b], DELTA)
	assert_lt(a._sim_soldier_hp.size(), 6, "under harsh figures the men who drove in die of it")
	assert_lt(b._sim_soldier_hp.size(), 6, "and so do the men they drove into")


## A wheeling block of six stepping into a foe's block, as in the body contact pass above, and the
## wheel's order. The blows' rolls are seeded, so two calls settle the same.
func _wheel_into_foe() -> Array:
	var a := _unit(6, 0, Vector2(500, 500))
	var b := _unit(6, 1, Vector2(500, 500))
	var o := Order.new_move(Vector2(800, 500))
	a.set_current_order(o)
	a.has_move_target = false
	a.begin_moving_wheel(o, 1, deg_to_rad(90.0))
	_stepped(a, Vector2(2, 0))
	_stepped(b, Vector2.ZERO)
	Replay.rng.seed = 2472
	return [[a, b] as Array[Unit], a.active_leaf()]


## The way a wheel's men lose to the bodies that stop them is read man by man before crush lays
## any of them out (ClearToWheel.lost in PushBackUnits.resolve): a crush that kills men of the wheel
## that tick leaves the wheel's loss as it is with no crush at all.
func test_a_wheel_loses_what_bodies_took_of_its_way_before_crush_lays_out_its_men() -> void:
	var off: Array = _wheel_into_foe()
	assert_true(off[0][0].is_wheeling(), "setup: the block wheels")
	SoldierCrush.light_time_s = 1e15   # crush all but harmless
	SoldierCrush.heavy_time_s = 1e14
	PushBackUnits.resolve(off[0], DELTA)
	assert_eq(off[0][0]._sim_soldier_hp.size(), 6, "setup: with no crush nobody dies")
	assert_ne(off[1].wheel_lost, Vector2.ZERO, "setup: the foe's men take some of the wheel's way")
	SoldierCrush.light_time_s = 1e-4   # harsh: the men pressed die of it this tick
	SoldierCrush.heavy_time_s = 1e-5
	var on: Array = _wheel_into_foe()
	PushBackUnits.resolve(on[0], DELTA)
	assert_lt(on[0][0]._sim_soldier_hp.size(), 6, "setup: crush lays out men of the wheel")
	assert_eq(on[1].wheel_lost, off[1].wheel_lost, "the wheel loses what it does with no crush")


## A blow and a crush on one tick: a runner of `a` is struck dead by a charging foe while his comrade,
## standing, is pressed by a foe stepping into him. The blow's dead are reaped first
## (PushBackStruck._land), and the comrade is harmed by his own load, closed up with the dead man's.
func test_a_man_pressed_on_the_tick_a_comrade_dies_of_a_blow_is_harmed_by_his_own_load() -> void:
	SoldierCrush.light_time_s = 1e15   # crush all but harmless: only the blow can kill the runner
	SoldierCrush.heavy_time_s = 1e14
	var units: Array[Unit] = _blow_and_press()
	PushBackUnits.resolve(units, DELTA)
	assert_eq(units[0]._sim_soldier_hp.size(), 1, "setup: the blow alone kills the runner")
	SoldierCrush.reset()   # the cited law
	units = _blow_and_press()
	var a: Unit = units[0]
	var hp: float = a._sim_soldier_hp[1]
	PushBackUnits.resolve(units, DELTA)
	assert_eq(a._sim_soldier_hp.size(), 1, "setup: the blow killed the runner and he was reaped")
	assert_eq(a._sim_compression.size(), 1, "his compression closed up with him")
	var profile: Dictionary = a.combat_profile()
	var own: float = SoldierCombat.relative_mass_from_kg(profile["body_mass_kg"]) / profile["mass"]
	var lost: float = SoldierCrush.harm(a._sim_compression[0] * minf(1.0, own), DELTA,
			profile["max_health"])
	assert_gt(lost, 0.0, "setup: the foe stepping into the comrade presses him")
	assert_almost_eq(a._sim_soldier_hp[0], hp - lost, 1e-6,
			"the comrade is harmed that tick by the load on his own body")


## Units `a` and `b` for the test above, in uid order.
func _blow_and_press() -> Array[Unit]:
	var charge: float = 2.0 * maxf(SoldierCombat.COLLISION_DAMAGE_MIN_SPEED,
			SoldierCombat.KNOCKBACK_SPEED_MAX)
	var run: float = 2.0 * SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
	var a := _unit(2, 0, Vector2(500, 500))
	var b := _unit(2, 1, Vector2(500, 500))
	a.uid = 1
	b.uid = 2
	var touch: float = a.soldier_body_radius() + b.soldier_body_radius()
	var runner := Vector2(500, 500)
	var stander := Vector2(500, 600)
	a._sim_soldier_pos = PackedVector2Array([runner, stander])
	a._sim_body_vel = PackedVector2Array([Vector2(-run, 0), Vector2.ZERO])
	a._sim_flight_dir = PackedVector2Array([Vector2.LEFT, Vector2.ZERO])
	a._sim_soldier_hp[0] = 1e-3   # any hard blow kills him
	b._sim_soldier_pos = PackedVector2Array([runner + Vector2(touch, 0), stander + Vector2(touch - 1.0, 0)])
	b._pos_at_step = PackedVector2Array([b._sim_soldier_pos[0], stander + Vector2(touch + 1.0, 0)])
	b._sim_body_vel = PackedVector2Array([Vector2(-charge, 0), Vector2(-1.0 / DELTA, 0)])
	return [a, b] as Array[Unit]


func test_a_man_pinned_against_rock_by_a_file_dies_in_the_cited_time() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]
	var men := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0, rock)
	var cited: float = SoldierCrush.time_to_kill(SoldierCrush.load_n(PressCrowd.pinned_compression(10)))
	assert_between(cited, QUICKEST_S, SLOWEST_S, "setup: ten men's push kills within the cited span")
	assert_almost_eq(t, cited, 0.05 * cited, "he dies when the cited law says that push kills")
	assert_lte(men[10].pos.x, 1e-3, "and his body never enters the rock")


func test_a_man_pressed_between_two_files_dies_in_the_cited_time() -> void:
	var men := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	men.append_array(PressCrowd.file(10, Vector2(0, 0), Vector2(-30, 0), 1))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0)
	var cited: float = SoldierCrush.time_to_kill(SoldierCrush.load_n(2.0 * 10.0 * ACCEL))
	assert_between(cited, QUICKEST_S, SLOWEST_S, "setup: ten men a side kill within the cited span")
	assert_almost_eq(t, cited, 0.05 * cited, "he dies when the cited law says that push kills")


## A pursuit and a run-in deal next to no crush harm: a man running down a man fleeing a little
## slower, and one running at full pace into a man standing, press with their legs' push, not with
## stopping a run within a tick (thousands of newtons, a blow over in the tick), and in ten seconds
## cost no man a thousandth of his health. A man only brushing a comrade's shoulder presses little.
func test_a_pursuit_and_a_run_in_deal_next_to_no_crush_harm() -> void:
	var graze := [PressCrowd.Man.new(Vector2(-TOUCH, TOUCH - 0.01), Vector2(PACE, 0), false), PressCrowd.Man.new(Vector2.ZERO)]
	var chase := [PressCrowd.Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false),
			PressCrowd.Man.new(Vector2.ZERO, Vector2(0.9 * PACE, 0), false)]
	var run_in := [PressCrowd.Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false), PressCrowd.Man.new(Vector2.ZERO)]
	for m in [graze[0], chase[0], chase[1], run_in[0]]:
		m.vel = m.drive
	assert_lt(PressCrowd.tick(graze).compression[1], 0.05 * ACCEL, "the graze presses him with little")
	var lost := [0.0, 0.0, 0.0, 0.0]
	var most: float = 0.0
	for t in range(600):
		var cs: Array = [PressCrowd.tick(chase), PressCrowd.tick(run_in)]
		if t == 0:
			assert_almost_eq(cs[1].compression[1], ACCEL, 1e-3, "the run-in with the runner's push")
		for k in range(4):
			var f: float = cs[k / 2].compression[k % 2]
			most = maxf(most, f)
			lost[k] += SoldierCrush.harm(f, DELTA, HEALTH)
	assert_lte(most, ACCEL * 1.001, "no tick loads a chest with more than one man's push")
	for k in range(4):
		assert_lt(lost[k], 1e-3 * HEALTH, "man %d of the chase and the run-in is barely harmed" % k)


## A rider's body in the press is horse and man as one; his own chest bears only his own mass's
## share of the force on them.
func test_a_rider_bears_his_own_share_of_the_press() -> void:
	var foot := _unit(1, 0, Vector2.ZERO)
	var horse := _unit(1, 0, Vector2(200, 0))
	horse.mount_type_id = LoadoutRegistry.MOUNT_WARHORSE
	horse.is_cavalry = true
	var p: Dictionary = horse.combat_profile()
	assert_gt(p["mass"], 2.0, "setup: the rider's body is horse and man")
	var big: float = 4000.0 / (SoldierCrush.chest_share * SoldierCrush.NEWTONS_PER_UNIT)
	foot._sim_compression = PackedFloat32Array([big])
	horse._sim_compression = PackedFloat32Array([big])
	var hf: float = foot._sim_soldier_hp[0]
	var hh: float = horse._sim_soldier_hp[0]
	SoldierCrush.harm_all([foot, horse] as Array[Unit], DELTA)
	var own: float = SoldierCombat.relative_mass_from_kg(p["body_mass_kg"]) / p["mass"]
	assert_almost_eq(hh - horse._sim_soldier_hp[0], SoldierCrush.harm(big * own, DELTA,
			p["max_health"]), 1e-4, "the rider is harmed by his own share of the load")
	assert_lt(hh - horse._sim_soldier_hp[0], hf - foot._sim_soldier_hp[0],
			"less than a man on foot under the same press")


# --- replay ------------------------------------------------------------------------------------

var _battle: Node = null
var _seen: Array = [{}, {}]   # per pass: tick -> every man's health, unit by unit
var _round: int = 0
var _crushed: float = 0.0   # crush harm the soldier ticks dealt, summed


## Each physics frame, before Battle's soldier tick: note every man's health as the last tick left
## it, and the crush harm that tick dealt (from the compression it wrote).
func _note() -> void:
	if _battle == null or not is_instance_valid(_battle) or not _battle.is_inside_tree():
		return
	var rows: Array = []
	for group in ["units", "routers"]:
		for o in _battle.get_tree().get_nodes_in_group(group):
			var u := o as Unit
			if u == null:
				continue
			rows.append([u.uid, u.soldiers, u._sim_soldier_hp])
			if u._sim_compression.size() == u._sim_soldier_hp.size():
				for f in u._sim_compression:
					_crushed += SoldierCrush.harm(f, DELTA, HEALTH)
	rows.sort()
	_seen[_round][_battle.current_tick()] = str(rows)


## Crush harm follows a rewind: after a restore the same men lose the same health on the same
## ticks as the first time, for the harm reads only the compression each tick writes afresh.
func test_crush_harm_replays_the_same_after_a_snapshot_restore() -> void:
	# Harsh enough that the brief presses of the fight crush, so the window has harm in it to compare.
	# The window is long enough to take in several: a man is pressed only now and then in this fight,
	# when a blow throws him onto another (SoldierSqueeze), and none of it falls in some 60-tick spans.
	const WINDOW: int = 150
	SoldierCrush.light_time_s = 3.0
	SoldierCrush.heavy_time_s = 0.5
	var prev_mode: int = Replay.mode
	Replay.forced_seed = 424242
	Replay.start_recording()
	Replay.mode = Replay.Mode.PLAYBACK
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 470, "count": 20},
		{"team": 1, "type": "Infantry", "x": 500, "y": 530, "count": 20, "facing": [0, -1]},
	]
	_battle.replay_snapshot_interval_ticks = 1000
	add_child_autofree(_battle)
	get_tree().physics_frame.connect(_note)
	while _battle.current_tick() < 90:
		await get_tree().physics_frame
	var snap: Dictionary = _battle.capture_snapshot()
	var at: int = _battle.current_tick()
	_crushed = 0.0
	while _battle.current_tick() < at + WINDOW:
		await get_tree().physics_frame
	assert_gt(_crushed, 0.0, "setup: the press crushed men in the window")
	_round = 1
	_battle.restore_snapshot(snap)
	while _battle.current_tick() < at + WINDOW:
		await get_tree().physics_frame
	get_tree().physics_frame.disconnect(_note)
	var compared: int = 0
	for t: int in _seen[1]:
		if t > at and _seen[0].has(t):
			compared += 1
			assert_eq(_seen[1][t], _seen[0][t], "tick %d: every man's health as the first time" % t)
	assert_gt(compared, 30, "setup: ticks after the restore were compared with the first run")
	Replay.mode = prev_mode
	Replay.forced_seed = -1
