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
func _tick(men: Array, rocks: Array[Rect2] = []) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var grown: Array[Rect2] = []
	for r in rocks:
		grown.append(r.grow(R))
	c.add_group(TOUCH, grown)
	c.add_group(TOUCH, grown)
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
	assert_eq(SoldierCrush.time_to_kill(623.0), INF, "the tolerable load does no harm")
	assert_eq(SoldierCrush.time_to_kill(300.0), INF, "nor does any lighter one")


func test_every_figure_is_configurable() -> void:
	SoldierCrush.tolerable_load_n = 100.0
	SoldierCrush.light_time_s = 60.0
	assert_almost_eq(SoldierCrush.time_to_kill(1112.0), 60.0, 1e-3, "the lighter case moves")
	assert_lt(SoldierCrush.time_to_kill(200.0), INF, "and a load once borne now harms")
	SoldierCrush.heavy_time_s = 5.0
	assert_almost_eq(SoldierCrush.time_to_kill(6227.0), 5.0, 1e-3, "the heavier case moves")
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


# TODO(#2096): a deep file's stored velocity inflates the compression, so these two die near the
# quick end of the span; tighten them to the cited law's time for the legs' push once it drains.
func test_a_man_pinned_against_rock_by_a_file_dies_within_the_cited_range() -> void:
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var men := _file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(Man.new(Vector2(0, 0)))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0, rock)
	assert_between(t, QUICKEST_S, SLOWEST_S, "he dies within the span of the cited cases")
	assert_lte(men[10].pos.x, TOUCH - R + 1e-3, "and his body never enters the rock")


func test_a_man_pressed_between_two_files_dies_within_the_cited_range() -> void:
	var men := _file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(Man.new(Vector2(0, 0)))
	men.append_array(_file(10, Vector2(0, 0), Vector2(-30, 0), 1))
	var t: float = _time_to_die(men, 10, SLOWEST_S + 1.0)
	assert_between(t, QUICKEST_S, SLOWEST_S, "he dies within the span of the cited cases")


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
