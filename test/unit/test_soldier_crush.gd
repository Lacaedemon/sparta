extends GutTest
## Crush damage (SoldierCrush): a man pressed past what he can bear, between bodies or between
## bodies and rock, is harmed by the load on his own body, more the harder and the longer he is
## pressed, and dies of it within the times the crowd-safety record gives (Hopkins et al. 1993:
## about 15 s under 6227 N, 4 to 6 minutes under 1112 N).

const DELTA := 1.0 / 60.0
const R := 4.5            # a foot soldier's body radius, wu
const TOUCH := 2.0 * R
const ACCEL := 30.0       # a foot soldier's body acceleration, wu/s^2
const PACE := 45.0        # a foot soldier's walking speed, wu/s
const HEALTH := 110.0     # a foot soldier's full health (SoldierCombat.combat_profile)
## The span of the two cited fatal cases: the quickest (15 s) to the slowest (6 minutes).
const QUICKEST_S := 15.0
const SLOWEST_S := 360.0


func before_each() -> void:
	SoldierCrush.reset()


func after_each() -> void:
	SoldierCrush.reset()


## A man of the crowd: where he stands, the velocity he drives at, and whether he stops short.
class Man:
	var pos: Vector2
	var vel: Vector2 = Vector2.ZERO
	var drive: Vector2 = Vector2.ZERO
	var stops: bool = true
	var team: int = 0

	func _init(p: Vector2, d: Vector2 = Vector2.ZERO, s: bool = true) -> void:
		pos = p
		drive = d
		stops = s


## One tick for `men`, as test_soldier_push_back's harness steps them; returns the crowd resolved.
func _tick(men: Array, rocks: Array[Rect2] = [], ground: Rect2 = Rect2()) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var grown: Array[Rect2] = []
	for r in rocks:
		grown.append(r.grow(R))
	c.add_group(TOUCH, grown, ground)
	c.add_group(TOUCH, grown, ground)
	for m: Man in men:
		var v: Vector2 = m.vel.move_toward(m.drive, ACCEL * DELTA)
		var held: bool = not rocks.is_empty() and not PathField.inside_any_rect(m.pos, rocks)
		c.add(m.pos, m.pos + v * DELTA, v, 1.0, R, ACCEL, m.team, m.team, m.stops, held, false,
				PACE, Vector2.ZERO, ACCEL)
	SoldierPushBack.settle(c, DELTA)
	for k in range(men.size()):
		men[k].pos = c.pos[k]
		men[k].vel = c.vel[k]
	return c


## A file of `pushers` men of `team` driving at `drive`, the nearest one body from `front`.
func _file(pushers: int, front: Vector2, drive: Vector2, team: int = 0) -> Array:
	var men := []
	var back: Vector2 = -drive.normalized() * TOUCH
	for k in range(pushers):
		var m := Man.new(front + back * float(pushers - k), drive, false)
		m.team = team
		men.append(m)
	return men


## Tick `men` (with `rocks`) until man `who` has lost all his health to crush, or `limit_s` has
## passed; returns the seconds it took (INF if he lived).
func _time_to_die(men: Array, who: int, limit_s: float, rocks: Array[Rect2] = []) -> float:
	var hp: float = HEALTH
	var t: float = 0.0
	while t < limit_s:
		var c := _tick(men, rocks)
		t += DELTA
		hp -= SoldierCrush.harm(c.compression[who], DELTA, HEALTH)
		if hp <= 0.0:
			return t
	return INF


func test_the_cited_cases_kill_in_their_cited_times() -> void:
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 15.0, 1e-3, "6227 N kills in about 15 s")
	var light: float = SoldierCrush.time_to_kill(1112.0)
	assert_between(light, 240.0, 360.0, "1112 N kills in 4 to 6 minutes")
	assert_eq(SoldierCrush.time_to_kill(800.0), INF, "the load a man pushing back bears does no harm")
	assert_eq(SoldierCrush.time_to_kill(623.0), INF, "nor does any lighter one")
	assert_lt(SoldierCrush.time_to_kill(801.0), INF, "and any heavier one does")


func test_every_figure_is_configurable() -> void:
	SoldierCrush.tolerable_load_n = 100.0
	SoldierCrush.light_time_s = 60.0
	assert_almost_eq(SoldierCrush.time_to_kill(1112.0), 60.0, 1e-3, "the lighter case moves")
	assert_lt(SoldierCrush.time_to_kill(200.0), INF, "and a load once borne now harms")
	SoldierCrush.heavy_time_s = 5.0
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 5.0, 1e-3, "the heavier case moves")
	SoldierCrush.chest_share = 1.0
	assert_almost_eq(SoldierCrush.load_n(10.0), 10.0 * SoldierCrush.NEWTONS_PER_UNIT, 1e-3,
			"and so does the share of compression on the chest")
	SoldierCrush.reset()
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 15.0, 1e-3, "reset puts the defaults back")


## A block standing touching, a man holding his ground against one comrade's push, and a man
## pressed against rock by a file of three: ordinary contact, none of it past what a man bears.
func test_no_harm_at_normal_press_levels() -> void:
	var block := []
	for k in range(9):
		block.append(Man.new(Vector2(float(k % 3), float(k / 3)) * (TOUCH - 1e-5)))
	var pair := [Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false), Man.new(Vector2(0, 0))]
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var pinned := _file(3, Vector2(0, 0), Vector2(30, 0))
	pinned.append(Man.new(Vector2(0, 0)))
	var lost: float = 0.0
	for _t in range(600):
		for c in [_tick(block), _tick(pair), _tick(pinned, rock)]:
			for f in (c as SoldierPushBack.Crowd).compression:
				lost += SoldierCrush.harm(f, DELTA, HEALTH)
	assert_eq(lost, 0.0, "no man of them is harmed in ten seconds of it")


func test_harm_grows_with_force_and_time() -> void:
	var tolerable_c: float = SoldierCrush.tolerable_load_n / (0.5 * SoldierCrush.NEWTONS_PER_UNIT)
	var last: float = 0.0
	for mult in [1.1, 1.5, 2.0, 4.0, 8.0]:
		var h: float = SoldierCrush.harm(tolerable_c * mult, DELTA, HEALTH)
		assert_gt(h, last, "a harder press harms more (%.1fx the tolerable load)" % mult)
		last = h
	assert_almost_eq(SoldierCrush.harm(tolerable_c * 2.0, 2.0 * DELTA, HEALTH), 2.0 * SoldierCrush.harm(
			tolerable_c * 2.0, DELTA, HEALTH), 1e-6, "and twice as long harms twice as much")
	# A deeper file pinning a man to the rock kills him sooner.
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var shallow := _file(10, Vector2(0, 0), Vector2(30, 0))
	shallow.append(Man.new(Vector2(0, 0)))
	var deep := _file(15, Vector2(0, 0), Vector2(30, 0))
	deep.append(Man.new(Vector2(0, 0)))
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
	# Loads of 0 N, 600 N (borne), 6000 N (harmful) and one lethal within a tick.
	u._sim_compression = PackedFloat32Array([0.0, 600.0 * per_n, 6000.0 * per_n, 1e9])
	SoldierCrush.harm_all([u] as Array[Unit], DELTA)
	assert_eq(u._sim_soldier_hp.size(), 3, "the man under the lethal load is laid out")
	assert_eq(u._sim_compression.size(), 3, "and his compression closes up with him")
	assert_eq(u._sim_soldier_hp[0], before[0], "a man nothing presses is not harmed")
	assert_eq(u._sim_soldier_hp[1], before[1], "nor is one under a load he bears")
	assert_almost_eq(u._sim_soldier_hp[2], before[2] - SoldierCrush.harm(6000.0 * per_n, DELTA,
			max_health), 1e-3, "a man under a harmful load loses what it does in a tick")
	assert_lt(u._sim_soldier_hp[2], before[2], "and that is more than nothing")


## Every man of `u` has just stepped `by` this tick, to where he stands now.
func _stepped(u: Unit, by: Vector2) -> void:
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	for i in range(u._pos_at_step.size()):
		u._pos_at_step[i] -= by


## The body contact pass harms the men it presses: a block that has just stepped into a foe's is
## held off him, and under figures harsh enough that any load kills, men of both blocks die of it.
func test_the_body_contact_pass_harms_the_men_it_presses() -> void:
	var a := _unit(6, 0, Vector2(500, 500))
	var b := _unit(6, 1, Vector2(500, 500))
	_stepped(a, Vector2(2, 0))
	_stepped(b, Vector2.ZERO)
	SoldierPushBack.resolve([a, b], DELTA)
	assert_eq(a._sim_soldier_hp.size() + b._sim_soldier_hp.size(), 12,
			"under the default figures one tick's shove kills nobody")
	SoldierCrush.tolerable_load_n = 0.0
	SoldierCrush.light_time_s = 1e-4
	SoldierCrush.heavy_time_s = 1e-5
	_stepped(a, Vector2(2, 0))
	_stepped(b, Vector2.ZERO)
	SoldierPushBack.resolve([a, b], DELTA)
	assert_lt(a._sim_soldier_hp.size(), 6, "under harsh figures the men who drove in die of it")
	assert_lt(b._sim_soldier_hp.size(), 6, "and so do the men they drove into")


## A file of k men driven into a man pressed against rock presses him with the k men's push, and
## the rock holds him with that less his own: 2 k - 1 men's push in all (each man's push is his
## strength, mass * accel).
func _pinned_compression(k: int) -> float:
	return (2.0 * k - 1.0) * ACCEL


func test_the_press_on_a_man_pinned_against_rock_is_what_the_file_pushes() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]   # he stands at its margin from the start
	for k in [1, 3, 6, 10, 15]:
		var men := _file(k, Vector2(0, 0), Vector2(30, 0))
		men.append(Man.new(Vector2(0, 0)))
		var c: SoldierPushBack.Crowd
		for _t in range(900):
			c = _tick(men, rock)
		assert_almost_eq(c.compression[k], _pinned_compression(k), 0.01 * _pinned_compression(k),
				"%d men pinning him press him with their push, not more" % k)


func test_a_man_pinned_against_rock_by_a_file_dies_in_the_cited_time() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]
	var men := _file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(Man.new(Vector2(0, 0)))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0, rock)
	var cited: float = SoldierCrush.time_to_kill(SoldierCrush.load_n(_pinned_compression(10)))
	assert_between(cited, QUICKEST_S, SLOWEST_S, "setup: ten men's push kills within the cited span")
	assert_almost_eq(t, cited, 0.05 * cited, "he dies when the cited law says that push kills")
	assert_lte(men[10].pos.x, 1e-3, "and his body never enters the rock")


func test_a_man_pressed_between_two_files_dies_in_the_cited_time() -> void:
	var men := _file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(Man.new(Vector2(0, 0)))
	men.append_array(_file(10, Vector2(0, 0), Vector2(-30, 0), 1))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0)
	var cited: float = SoldierCrush.time_to_kill(SoldierCrush.load_n(2.0 * 10.0 * ACCEL))
	assert_between(cited, QUICKEST_S, SLOWEST_S, "setup: ten men a side kill within the cited span")
	assert_almost_eq(t, cited, 0.05 * cited, "he dies when the cited law says that push kills")


## The edge of a man's ground holds him as rock does, but it is not a body: a file driving him
## against it presses him with its own push only, and the edge adds nothing.
func test_the_edge_of_his_ground_does_not_press_him() -> void:
	var men := _file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(Man.new(Vector2(0, 0)))
	var c: SoldierPushBack.Crowd
	for _t in range(900):
		c = _tick(men, [], Rect2(-500, -50, 500, 100))   # he starts at the edge, as for the rock
	assert_lte(men[10].pos.x, 1e-3, "setup: the edge holds him")
	assert_almost_eq(c.compression[10], 10.0 * ACCEL, 0.01 * 10.0 * ACCEL,
			"he is pressed by the file alone")


## A man running past a comrade who only brushes his shoulder is stopped by little, and presses him
## with little: not with the whole of his running step, as a man who runs into him head-on does.
func test_a_graze_presses_with_little_and_a_head_on_blow_with_the_whole_step() -> void:
	var graze := [Man.new(Vector2(-TOUCH, TOUCH - 0.01), Vector2(PACE, 0), false), Man.new(Vector2.ZERO)]
	graze[0].vel = Vector2(PACE, 0)
	var head_on := [Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false), Man.new(Vector2.ZERO)]
	head_on[0].vel = Vector2(PACE, 0)
	var running: float = PACE / DELTA   # mass 1 stopped from his pace within a tick
	assert_lt(_tick(graze).compression[1], 0.05 * running, "the graze presses him with little")
	assert_gt(_tick(head_on).compression[1], 0.5 * running, "the head-on blow with most of the step")


## A man running at the back of a man fleeing as fast as he follows is not stopped by him, and
## presses him with nothing: a pursuit is no blow.
func test_a_man_fleeing_as_fast_as_he_is_followed_is_not_pressed() -> void:
	var men := [Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false),
			Man.new(Vector2.ZERO, Vector2(PACE, 0), false)]
	for m in men:
		m.vel = Vector2(PACE, 0)
	var most: float = 0.0
	for _t in range(30):
		most = maxf(most, _tick(men).compression[1])
	assert_lt(most, 0.05 * PACE / DELTA, "the man fled from is not pressed")


## Rock is real: a felled man carried into it this tick is pressed by it as a standing man is,
## with what stopping him takes (his mass times his speed into it, over a tick).
func test_a_felled_man_carried_into_rock_is_pressed_by_it() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(R, -50, 40, 100).grow(R)]
	c.add_group(TOUCH, rocks)
	var v := Vector2(60.0, 0)
	c.add(Vector2.ZERO, v * DELTA, v, 1.0, R, ACCEL, 0, 0, false, true, true, PACE, Vector2.ZERO, ACCEL)
	SoldierPushBack.settle(c, DELTA)
	assert_gt(c.compression[0], 0.0, "the rock presses a felled man carried into it")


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
	# Harsh enough that ordinary melee contact crushes, so the window has harm in it to compare.
	SoldierCrush.tolerable_load_n = 1.0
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
	while _battle.current_tick() < at + 60:
		await get_tree().physics_frame
	assert_gt(_crushed, 0.0, "setup: the press crushed men in the window")
	_round = 1
	_battle.restore_snapshot(snap)
	while _battle.current_tick() < at + 60:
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
