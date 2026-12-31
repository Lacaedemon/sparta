extends GutTest
## Countermarch (exelismos): reverses which end of the block faces the enemy by
## marching files through each other, each man after the man ahead of him in his file (Exelismos).
## Isolated per-unit tests: _think() plus the soldier step driven tick by tick, no Battle scene --
## see test_countermarch_battle.gd for the full-scene proof and test_exelismos.gd for the men.

const TICK: float = 1.0 / 60.0


## A seeded unit whose grid has a PARTIAL last rank: 60 men at 8 files = 7 full ranks + 4.
## Same shape test_reform_ranks.gd uses, so the countermarch's reform step can be checked the
## same way: does a FULL rank end up leading, with the partial rank tucked to the new rear.
## Staged in open (loose) order, the order the files pass through each other in, so the
## countermarch begins at once rather than opening the block first (CloseOrderDrill).
func _make_partial_unit() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.set_formation(Unit.FORMATION_LOOSE)
	u.seed_sim_soldiers()
	return u


## How many bodies stand in the unit's FRONT row: within half a rank spacing of the front-most
## body, measured by projection onto the unit's facing. Mirrors test_reform_ranks.gd's helper.
func _front_row_count(u: Unit) -> int:
	var best: float = -INF
	var proj: PackedFloat32Array = PackedFloat32Array()
	for p in u._sim_soldier_pos:
		var d: float = (p - u.position).dot(u.facing)
		proj.push_back(d)
		best = maxf(best, d)
	var count: int = 0
	for d in proj:
		if best - d < Unit.FORMATION_SPACING * 0.5:
			count += 1
	return count


## True when body index stands in the unit's FRONT row.
func _in_front_row(u: Unit, index: int) -> bool:
	var best: float = -INF
	for p in u._sim_soldier_pos:
		best = maxf(best, (p - u.position).dot(u.facing))
	var d: float = (u._sim_soldier_pos[index] - u.position).dot(u.facing)
	return best - d < Unit.FORMATION_SPACING * 0.5


## One sim tick of the isolated unit: the full unit layer plus the soldier-body arrival, the
## same two layers Battle drives each physics tick. Mirrors test_reform_ranks.gd's helper.
func _tick(u: Unit) -> void:
	u._physics_process(TICK)
	u.step_sim_soldiers(TICK)
	SoldierBodies.couple(u, TICK)


## Run the whole countermarch to its end (current_order retires), or give up after `budget` ticks:
## eight ranks in open order go through one another in about 20 s, 1200 ticks.
func _run_to_completion(u: Unit, budget: int = 1800) -> void:
	for _i in range(budget):
		if u.current_order == null:
			return
		_tick(u)


# --- gating: the standalone drill contract every drill shares --------------

func test_countermarch_noops_while_fighting() -> void:
	var u := _make_partial_unit()
	u.state = Unit.State.FIGHTING
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_null(u.current_order, "a fighting unit refuses the drill, like conversio/wheel")


func test_countermarch_noops_before_bodies_are_seeded() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 40
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	# No seed_sim_soldiers() call: _can_drill() requires seeded bodies.
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_null(u.current_order, "a pre-seed unit refuses the drill")


# --- pure target-point geometry, one per variant ----------------------------

func test_countermarch_target_macedonian_takes_the_ground_before_the_old_front() -> void:
	var u := _make_partial_unit()
	var depth: float = u._countermarch_march_distance()
	assert_gt(depth, 0.0, "a multi-rank block has a real depth to march")
	var target: Vector2 = u._countermarch_target(Unit.CountermarchVariant.MACEDONIAN)
	assert_true(target.is_equal_approx(u.position + u.facing * depth),
		"Macedonian: before the old front, away from a foe behind")


func test_countermarch_target_laconian_takes_the_ground_behind_the_old_rear() -> void:
	var u := _make_partial_unit()
	var depth: float = u._countermarch_march_distance()
	var target: Vector2 = u._countermarch_target(Unit.CountermarchVariant.LACONIAN)
	assert_true(target.is_equal_approx(u.position - u.facing * depth),
		"Laconian: behind the old rear, toward a foe there")


func test_countermarch_target_choral_stays_on_the_same_ground() -> void:
	var u := _make_partial_unit()
	var target: Vector2 = u._countermarch_target(Unit.CountermarchVariant.CHORAL)
	assert_eq(target, u.position, "Choral/Persian: no net translation at all")


func test_countermarch_march_distance_is_zero_for_a_single_rank() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 6
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.frontage_override = 8   # clamped to max_soldiers: 6 men in one single rank
	u.seed_sim_soldiers()
	assert_eq(u._countermarch_march_distance(), 0.0,
		"a single rank has no depth to march -- Macedonian/Laconian degenerate to Choral")


# --- full arc, one per variant: about-face, reform, (maybe) march ----------

func test_macedonian_countermarch_reverses_facing_reforms_and_withdraws() -> void:
	var u := _make_partial_unit()
	var start_facing: Vector2 = u.facing
	var start_pos: Vector2 = u.position
	var depth: float = u._countermarch_march_distance()
	u.countermarch(Unit.CountermarchVariant.MACEDONIAN)
	assert_eq(u.countermarch_variant(), Unit.CountermarchVariant.MACEDONIAN, "the order is taken")

	_run_to_completion(u)
	assert_null(u.current_order, "the whole composite retired within its budget")
	assert_true(u.facing.is_equal_approx(-start_facing),
		"the unit ended facing the reverse of its start heading")
	assert_lt(u.position.distance_to(start_pos + start_facing * depth), 6.0,
		"the block gave up its own depth, with its new front near its old one")
	assert_eq(_front_row_count(u), 8,
		"a FULL rank fronts the new heading -- the reform brought it forward, not the 4-man partial")


func test_laconian_countermarch_reverses_facing_reforms_and_advances() -> void:
	var u := _make_partial_unit()
	var start_facing: Vector2 = u.facing
	var start_pos: Vector2 = u.position
	var depth: float = u._countermarch_march_distance()
	u.countermarch(Unit.CountermarchVariant.LACONIAN)

	_run_to_completion(u)
	assert_null(u.current_order, "the whole composite retired within its budget")
	assert_true(u.facing.is_equal_approx(-start_facing),
		"the unit ended facing the reverse of its start heading")
	assert_lt(u.position.distance_to(start_pos - start_facing * depth), 6.0,
		"the block gained its own depth, with its new rear near its old one")
	assert_eq(_front_row_count(u), 8, "a FULL rank fronts the new heading here too")


func test_choral_countermarch_reverses_facing_reforms_and_stays_put() -> void:
	var u := _make_partial_unit()
	var start_facing: Vector2 = u.facing
	var start_pos: Vector2 = u.position
	u.countermarch(Unit.CountermarchVariant.CHORAL)

	_run_to_completion(u)
	assert_null(u.current_order, "the whole composite retired within its budget")
	assert_true(u.facing.is_equal_approx(-start_facing),
		"the unit ended facing the reverse of its start heading")
	assert_lt(u.position.distance_to(start_pos), 1.0,
		"Choral/Persian: the block reverses on the very ground it already stood on")
	assert_eq(_front_row_count(u), 8, "the reform still brings a full rank to the new front")


## Per-soldier identity check.
## A countermarch drill traverses files through each other, so the original
## front rank (indices 0..7) ends at the new front row, not the partial rank.
func test_countermarch_traversal_places_original_front_rank_at_new_front() -> void:
	var u := _make_partial_unit()
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	_run_to_completion(u)
	assert_null(u.current_order, "the countermarch composite completed")
	for i in range(8):
		assert_true(_in_front_row(u, i),
			"soldier %d from original front rank ends in the new front row" % i)
	for i in range(56, 60):
		assert_false(_in_front_row(u, i),
			"partial-rank soldier %d from original rear does not end in the new front row" % i)


func test_countermarch_reports_order_summary_with_the_variant_name() -> void:
	var u := _make_partial_unit()
	u.countermarch(Unit.CountermarchVariant.LACONIAN)
	assert_eq(u.order_summary(), "Countermarching (Laconian)",
		"the HUD panel names the running variant, ahead of the generic about-facing text")


## The files go through the intervals: nobody carries the block, so no march is parked on the order, and
## the unit's facing turns only once its men have.
func test_the_men_go_and_the_block_is_not_marched() -> void:
	var u := _make_partial_unit()
	u.countermarch(Unit.CountermarchVariant.MACEDONIAN)
	for _i in range(200):
		_tick(u)
		assert_false(u.has_move_target, "nobody is marched as a body")
	assert_true(u.facing.is_equal_approx(Vector2.DOWN), "most of the men still face the old front")
	assert_true(u._sim_soldier_facing[0].is_equal_approx(Vector2.UP), "the file leaders have faced about")


# --- Battle.enqueue_countermarch: the recorded-order path -------------------

## Unlike conversio/quarter-turn (visual-only, never recorded), a Macedonian/Laconian
## countermarch moves the regiment, so Battle.enqueue_countermarch must respect the same
## playback guard every other recorded order (enqueue_wheel, enqueue_order, ...) has.
func test_enqueue_countermarch_noops_during_playback() -> void:
	var b = load("res://scripts/Battle.gd").new()
	autofree(b)
	var u := _make_partial_unit()
	u.uid = 77
	b._by_uid[77] = u
	var prev_mode: int = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	b.enqueue_countermarch([77], Unit.CountermarchVariant.MACEDONIAN)
	Replay.mode = prev_mode
	assert_null(u.current_order, "a countermarch command issued during playback is dropped")
