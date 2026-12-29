extends GutTest
## A block too big to have its deal set right in one tick (DealUnderWay) waits for it standing fast,
## and gets the places one go would deal it.

const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const PITCH := 18.0
const DEST := Vector2(500, 600)
# Longer than any deal here takes; a cap, not a reading.
const DEAL_TICKS := 100

var _battle: Node = null
var _prev_mode: int


func before_each() -> void:
	_prev_mode = Replay.mode


func after_each() -> void:
	Replay.mode = _prev_mode
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The lateral deal of `count` men onto `files` files, not yet set right: men standing on `from`
## files, or scattered as a routed block rallies if `from` is 0.
func _lateral(count: int, from: int, files: int) -> DealUnderWay:
	var here: PackedVector2Array = UnitFormation.file_major_block_slots(
			UnitFormation.file_ids_in_index_order(UnitFormation.file_capacities(count, maxi(1, from))),
			maxi(1, from), PITCH)
	if from == 0:
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in range(count):
			here[i] = Vector2(rng.randfn(0.0, 150.0), rng.randfn(0.0, 150.0))
	var dealt: PackedInt32Array = UnitFormation.deal_file_ids_by_lateral_order(here,
			UnitFormation.file_capacities(count, files))
	return DealUnderWay.new(here, dealt, UnitFormation.deal_ranks_by_depth(here, dealt), PITCH, PITCH)


## The places `deal` ends with when it is worked out at one go from its start.
func _at_one_go(deal: UncrossedDeal) -> Array:
	var whole := UncrossedDeal.new(deal.here, deal.files, deal.ranks, deal.file_pitch, deal.rank_pitch)
	whole.go_on(UncrossedDeal.EVERY_PAIR)
	return [whole.files, whole.ranks]


## However few pairs it looks at at a time, and saved and made again each time, it deals the same.
func test_a_deal_spread_out_deals_the_same_places() -> void:
	for spec in [[150, 10, 21, 700], [150, 10, 6, 1], [100, 0, 12, 300], [501, 10, 21, 20000],
			[501, 0, 33, 20000], [1000, 30, 40, 124750]]:
		var deal: DealUnderWay = _lateral(spec[0], spec[1], spec[2])
		var whole: Array = _at_one_go(deal)
		assert_ne(whole, [deal.files, deal.ranks], "precondition: there is something to set right")
		var times: int = 1
		while not deal.go_on(spec[3]):
			deal = DealSnapshot.restored(DealSnapshot.saved(deal))
			times += 1
		assert_gt(times, 2, "precondition: it took several goes %s" % [spec])
		assert_eq([deal.files, deal.ranks], whole, "the same places %s" % [spec])


## `count` Spearmen in `order` on `from` files ordered onto `files`, 40 ticks after the battle
## starts. Returns once the files are dealt.
func _re_form(count: int, from: int, files: int, order: int = Unit.FORMATION_NORMAL,
		others: Array = []) -> Unit:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": count,
			"facing": [0, 1], "formation": order, "frontage": from}] + others
	_battle.terrain = []   # open ground: no wood for a man to go round
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	await _order(u, files)
	return u


func _order(u: Unit, files: int) -> void:
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, files)
	for _i in range(DEAL_TICKS):
		await get_tree().physics_frame
		if u._file_assignment_files == files:
			return


## Wait until the deal under way is done, and return the ticks that took.
func _until_dealt(u: Unit) -> int:
	for t in range(DEAL_TICKS):
		if u._deal_under_way == null:
			return t
		await get_tree().physics_frame
	return DEAL_TICKS


## The places one go would deal the men of `u` from where they stood as its deal began: the men have
## the lateral deal until then.
func _due(u: Unit) -> Array:
	var d: DealUnderWay = u._deal_under_way
	return _at_one_go(DealUnderWay.new(d.here, u._sim_soldier_file, u._sim_soldier_rank,
			d.file_pitch, d.rank_pitch))


func _places(u: Unit) -> Array:
	return [u._sim_soldier_file, u._sim_soldier_rank]


## The largest block dealt at once does not wait; one more man and it does. A block big enough to
## wait several ticks (1200 men) stands fast while it waits: nobody stirs.
func test_only_a_block_over_the_limit_waits_and_it_stands_fast() -> void:
	var small: Unit = await _re_form(DealUnderWay.MOST_MEN, 20, 33)
	assert_null(small._deal_under_way, "it has its places at once")
	_battle.free()
	var over: Unit = await _re_form(DealUnderWay.MOST_MEN + 1, 20, 33)
	assert_not_null(over._deal_under_way, "one more man and it waits for them")
	_battle.free()
	var u: Unit = await _re_form(1200, 20, 33)
	assert_not_null(u._deal_under_way, "a bigger block waits for them")
	var due: Array = _due(u)
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var timer: float = u.active_leaf().reform_timer
	for _i in range(5):
		await get_tree().physics_frame
	assert_gt(u._order_response_timer, 0.0, "precondition: it has yet to respond to the order")
	u._order_response_timer = 0.0
	for _i in range(5):
		await get_tree().physics_frame
	assert_not_null(u._deal_under_way, "precondition: it still waits")
	assert_eq(u._sim_soldier_pos, stood, "and stands where it stood")
	assert_eq(u.active_leaf().reform_timer, timer, "and its time to walk has not begun")
	assert_lt(await _until_dealt(u), DEAL_TICKS, "the deal ends")
	assert_eq(_places(u), due, "with the places one go would deal")


## In tight order the men stand near enough to change places (NeighboursTrade), but nobody does before
## the places are dealt.
func test_nobody_changes_places_while_they_are_dealt() -> void:
	var u: Unit = await _re_form(1200, 33, 20, Unit.FORMATION_TIGHT)
	assert_not_null(u._deal_under_way, "precondition: it waits")
	var lateral: Array = _places(u).duplicate(true)
	for _i in range(4):
		await get_tree().physics_frame
	assert_not_null(u._deal_under_way, "it still waits")
	assert_eq(_places(u), lateral, "and nobody has changed places")


## Blocks of 501 and 600 men that stood for good pressed against each other with the lateral deal
## alone. Each has a quarter more ticks than it takes when the whole deal is made in one tick.
func test_a_big_block_marches_with_every_man_in_place() -> void:
	for spec in [[501, 10, 21, 1430], [501, 10, 6, 1765], [600, 20, 30, 575], [501, 20, 33, 530]]:
		var u: Unit = await _re_form(spec[0], spec[1], spec[2])
		for _t in range(spec[3]):
			await get_tree().physics_frame
			if u.has_move_target:
				break
		assert_true(u.has_move_target, "the block marches %s" % [spec])
		assert_true(u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE),
				"with every man on his place %s" % [spec])
		_battle.free()
		_battle = null
		await get_tree().physics_frame


## A battle resumed from a snapshot in the middle of the deal goes on as the uninterrupted one did.
func test_a_deal_goes_on_from_a_snapshot_as_it_would_have() -> void:
	Replay.start_recording()
	var u: Unit = await _re_form(1200, 20, 33)
	for _i in range(4):
		await get_tree().physics_frame
	await get_tree().process_frame   # between ticks, as a seek (Battle.seek_to_tick) restores
	assert_gt(u._deal_under_way.next + u._deal_under_way.turn, 1, "precondition: in the middle")
	var snap: Dictionary = _battle.capture_snapshot()
	var runs: Array = [[], []]
	for run in runs:
		for _t in range(40):
			await get_tree().physics_frame
			u = _battle._units.get_child(_battle._units.get_child_count() - 1)
			run.append([u._deal_under_way == null, u._sim_soldier_pos.duplicate(),
					u._sim_soldier_file.duplicate(), u._sim_soldier_rank.duplicate()])
		await get_tree().process_frame
		Replay.mode = Replay.Mode.PLAYBACK   # a seek restores in playback
		_battle.restore_snapshot(snap)
	assert_false(runs[0][0][0], "precondition: it was not done at the snapshot")
	assert_true(runs[0][-1][0], "precondition: it was done soon after")
	for k in range(4):
		var of_run: Callable = func(run: Array) -> Array: return run.map(
				func(tick: Array) -> Variant: return tick[k])
		assert_true(of_run.call(runs[0]) == of_run.call(runs[1]), "%s go on the same" % [
				["the wait", "the men", "their files", "their ranks"][k]])


## An order for other files begins a deal of its own from where the men stand. One for the same files,
## or a march after the usual hold, leaves the deal to go on, and the block marches once it is done. A
## march straight off drops it, with the lateral deal left standing.
func test_an_order_in_the_middle_of_a_deal() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	var due: Array = _due(u)
	await _order(u, 33)
	assert_not_null(u._deal_under_way, "precondition: the order came in the middle")
	await _until_dealt(u)
	assert_eq(_places(u), due, "the same order again changes nothing")
	_battle.free()
	u = await _re_form(1200, 20, 33)
	due = _due(u)
	u.reform_before_move = true
	_battle.enqueue_order([u.uid], Vector2(500, 900), -1)
	for _i in range(5):
		await get_tree().physics_frame
	assert_eq(u.active_leaf().target_pos, Vector2(500, 900), "precondition: the march is ordered")
	assert_not_null(u._deal_under_way, "and waits for the deal")
	await _until_dealt(u)
	assert_false(u.has_move_target, "it did not march before")
	assert_eq(_places(u), due, "and the men get their places")
	for _i in range(DEAL_TICKS):
		await get_tree().physics_frame
	assert_true(u.has_move_target, "and march")
	_battle.free()
	u = await _re_form(1200, 20, 33)
	await _order(u, 44)
	assert_not_null(u._deal_under_way, "it waits for the new deal")
	due = _due(u)
	await _until_dealt(u)
	assert_eq(_places(u), due, "and gets it")
	_battle.free()
	u = await _re_form(1200, 20, 33)
	u.reform_before_move = false
	_battle.enqueue_order([u.uid], Vector2(500, 900), -1)
	await _goes_with_the_lateral_deal(u, "a march straight off")


## `u`, just ordered off in the middle of its deal, waits until it answers the order, and then goes with
## the lateral deal, its men going round each other.
func _goes_with_the_lateral_deal(u: Unit, what: String) -> void:
	var lateral: Array = _places(u).duplicate(true)
	await get_tree().physics_frame
	assert_gt(u._order_response_timer, 0.0, "precondition: %s has yet to be answered" % what)
	assert_true(DealUnderWay.waited_for(u), "until then the men wait")
	u._order_response_timer = 0.0
	for _i in range(2):
		await get_tree().physics_frame
	assert_eq(u.state, Unit.State.MOVING, "precondition: %s is under way" % what)
	assert_null(u._deal_under_way, "%s drops the deal" % what)
	assert_eq(_places(u), lateral, "the men keep the places they have")
	_re_form_hold(u)
	assert_false(OnHisWay.straight_in(u), "and go round each other, even in a hold to re-form")


## Put `u` in the hold of an order that re-forms it, as it walks to its places.
func _re_form_hold(u: Unit) -> void:
	u.set_current_order(Order.new_move(DEST))
	u.active_leaf().reform_timer = 1.0
	u.active_leaf().reform_settle_eps = Unit.REFORM_SETTLE_EPS_RESHAPE
	assert_true(u._reform_holding(), "precondition: it holds to re-form")


## An attack or a support sends the block off without a march's mark, and it goes all the same.
func test_an_attack_or_a_support_drops_the_deal() -> void:
	for order in [0, Unit.ORDER_SUPPORT]:
		var u: Unit = await _re_form(1200, 20, 33, Unit.FORMATION_NORMAL, [
				{"team": 0 if order == Unit.ORDER_SUPPORT else 1, "type": "Infantry", "x": 1000,
				"y": 320, "count": 60, "facing": [-1, 0]}])
		var other: Unit = _battle._units.get_child(1)
		_battle.enqueue_order([u.uid], other.position, other.uid, order)
		assert_false(u.has_move_target, "precondition: it has no mark to march to")
		await _goes_with_the_lateral_deal(u, "a support" if order == Unit.ORDER_SUPPORT else "an attack")
		_battle.free()


## A block ordered to re-form on the march still reads as marching until it answers, and waits.
func test_a_block_re_formed_on_the_march_waits() -> void:
	var u: Unit = await _re_form(1200, 20, 20)
	u.reform_before_move = false
	_battle.enqueue_order([u.uid], Vector2(500, 900), -1)
	for _i in range(DEAL_TICKS):
		await get_tree().physics_frame
		if u.state == Unit.State.MOVING:
			break
	await _order(u, 33)
	assert_eq(u.state, Unit.State.MOVING, "precondition: it has yet to halt")
	var due: Array = _due(u)
	await get_tree().physics_frame
	assert_not_null(u._deal_under_way, "it waits")
	assert_lt(await _until_dealt(u), DEAL_TICKS, "the deal ends")
	assert_eq(_places(u), due, "and the men get their places")


## A march to the rear turns the men where they stand, and they wait until the turn is done. With every
## rank full the block then goes, and the deal is dropped. With a short one it holds to reverse its
## ranks, and the men get the places one go would deal them from there.
func test_a_march_to_the_rear_in_the_middle_of_a_deal() -> void:
	for files in [40, 44]:
		var u: Unit = await _re_form(3000, 30, files)
		_battle.enqueue_order([u.uid], u.position + Vector2(0, -250), -1)
		await get_tree().physics_frame
		assert_true(u.is_order_turning() and DealUnderWay.waited_for(u), "precondition: it turns and waits")
		for _i in range(DEAL_TICKS):
			await get_tree().physics_frame
			if not u.is_order_turning():
				break
			assert_true(DealUnderWay.waited_for(u), "its men wait through the turn")
		if files == 40:
			await get_tree().physics_frame
			await get_tree().physics_frame
			assert_eq(u.state, Unit.State.MOVING, "precondition: it goes")
			assert_true(u._deal_dropped, "and the deal is dropped")
		else:
			assert_true(u._reform_holding(), "precondition: it holds to reverse its ranks")
			assert_true(DealUnderWay.waited_for(u), "and its men wait for a new deal")
			await get_tree().physics_frame   # in which it begins
			var due: Array = _due(u)
			for _i in range(5 * DEAL_TICKS):
				await get_tree().physics_frame
				if u._deal_under_way == null:
					break
			assert_false(u._deal_dropped, "which ends")
			assert_eq(_places(u), due, "with the places one go would deal")
		_battle.free()


## The orders a player can give `u` in the middle of its deal, by name.
func _orders(u: Unit, files: int) -> Dictionary:
	var march: Callable = func(hold: bool, way: Vector2) -> void:
		u.reform_before_move = hold
		_battle.enqueue_order([u.uid], u.position + way, -1)
	return {
		"a form-up on the same files": _battle.enqueue_form_up.bind([u.uid], DEST, u.facing.angle(), files),
		"a form-up on other files": _battle.enqueue_form_up.bind([u.uid], DEST, u.facing.angle(), files - 5),
		"a march": march.bind(true, u.facing * 300.0),
		"a march straight off": march.bind(false, u.facing * 300.0),
		"a march to the rear": march.bind(true, u.facing * -300.0),
		"a march to the side": march.bind(true, u.facing.orthogonal() * 500.0),
		"the [ key": _battle.enqueue_frontage.bind([u.uid], -4),
		"the ] key": _battle.enqueue_frontage.bind([u.uid], 4),
		"an about-face": u.conversio,
		"a wheel": _battle.enqueue_wheel.bind([u.uid], 1),
		"a countermarch": _battle.enqueue_countermarch.bind([u.uid], 0),
	}


## Give `u` the order `what` in the middle of its deal. If the block then ends its wait without having
## gone, no two of its men have places that lie the other way about from where the two stood.
func _ends_its_wait_uncrossed(u: Unit, what: String, files: int) -> void:
	assert_true(DealUnderWay.waited_for(u), "precondition: it waits")
	_orders(u, files)[what].call()
	var stood := PackedVector2Array()
	for _i in range(5 * DEAL_TICKS):
		stood = u._slot_frame_positions(u.soldiers)
		await get_tree().physics_frame
		if u._deal_under_way == null:
			break
	assert_null(u._deal_under_way, "%s: the wait ends" % what)
	if u._deal_dropped:
		assert_eq(u.state, Unit.State.MOVING, "%s: only a block that goes drops its deal" % what)
		return
	var crossed: int = 0
	var place := PackedVector2Array()
	for i in range(u.soldiers):
		place.append(Vector2(u._sim_soldier_file[i] * u.file_pitch_wu(),
				u._sim_soldier_rank[i] * u.rank_pitch_wu()))
		for j in range(i):
			crossed += 1 if (stood[j] - stood[i]).dot(place[j] - place[i]) < -0.01 else 0
	assert_eq(crossed, 0, "%s: no two men have places the wrong way about" % what)


## In its first deal, after a form-up (which holds to re-form) and after the ] key (which does not).
func test_no_order_in_the_first_deal_leaves_places_crossed() -> void:
	for hold in [true, false]:
		for what in ["a form-up on the same files", "a form-up on other files", "a march",
				"a march straight off", "a march to the rear", "a march to the side", "the [ key",
				"the ] key", "an about-face", "a wheel", "a countermarch"]:
			var u: Unit = await _re_form(1210, 20, 33 if hold else 20)
			if not hold:
				u.set_current_order(null)   # let the form-up go, which left it on its files
				_battle.enqueue_frontage([u.uid], 13)
				for _i in range(2):
					await get_tree().physics_frame
			assert_eq(u._reform_holding(), hold, "precondition: whether it holds to re-form")
			await _ends_its_wait_uncrossed(u, what, 33)
			_battle.free()


## In its second, which begins once a block with a short rear rank has turned about to march to the rear.
## The mirror that turn arms is taken off by the next order, which writes the files over.
func test_no_order_in_the_second_deal_leaves_places_crossed() -> void:
	for what in CoverageLength.cases(["a form-up on the same files", "a form-up on other files",
			"a march", "a march straight off", "a march to the rear", "a march to the side",
			"the [ key", "the ] key", "an about-face", "a wheel", "a countermarch"], [1, 4]):
		var u: Unit = await _re_form(3000, 30, 44)
		_battle.enqueue_order([u.uid], u.position + Vector2(0, -250), -1)
		for _i in range(DEAL_TICKS):
			await get_tree().physics_frame
			if u._reform_holding() and not u.is_order_turning() and u._formation_mirror_x:
				break
		assert_true(u._formation_mirror_x, "precondition: it has turned about")
		for _i in range(2):
			await get_tree().physics_frame
		await _ends_its_wait_uncrossed(u, what, 44)
		_battle.free()


## A new deal due in the place of one written over is still due after a snapshot, and begins.
func test_a_deal_due_outlives_a_snapshot() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	u.note_file_assignment_changed()
	var snap: Dictionary = u.to_snapshot_dict()
	u._deal_under_way.due = false
	u.apply_snapshot_dict(snap)
	assert_true(u._deal_under_way.due, "it is due")
	await get_tree().physics_frame
	assert_false(u._deal_under_way.due, "and begins in the next tick")


## Men dealt their places while the block turned about to march to the rear have the whole walk there
## ahead of them when it holds to reverse its ranks. They go straight in, as in any other re-form: after
## 600 ticks no man is more than a pitch and a half from his place, where men sent round the block were
## up to four and a half.
func test_men_dealt_places_walk_straight_in_after_a_turn_about() -> void:
	var u: Unit = await _re_form(1210, 20, 33)
	_battle.enqueue_order([u.uid], u.position + Vector2(0, -250), -1)
	for _i in range(DEAL_TICKS):
		await get_tree().physics_frame
		if u._reform_holding():
			break
	assert_eq(u.active_leaf().reform_settle_eps, Unit.REFORM_SETTLE_EPS,
			"precondition: it holds to reverse its ranks")
	assert_true(u._deal_under_way == null and OnHisWay.straight_in(u), "its men walk straight in")
	var snap: Dictionary = u.to_snapshot_dict()
	u._deal_given = false
	u.apply_snapshot_dict(snap)
	assert_true(OnHisWay.straight_in(u), "after a snapshot too")
	for _i in range(600):
		await get_tree().physics_frame
	assert_true(u._reform_bodies_settled(1.5 * u.file_pitch_wu()), "and every man gets there or near it")
	u._sim_soldier_pos = u.soldier_world_slots(u.soldiers)
	u._sim_soldier_pos[0].x += 3.0
	for _i in range(3):
		await get_tree().physics_frame
	assert_true(u.has_move_target, "the block marches once they are as near as in any other re-form")
	assert_false(u._deal_given, "and has that walk behind it")


## A foe who comes into contact ends the wait, and the time to walk runs on, so the block is not kept
## from fighting. Nor does a block already in contact wait at all.
func test_a_foe_in_contact_ends_the_wait() -> void:
	var u: Unit = await _re_form(1200, 40, 33, Unit.FORMATION_NORMAL, [
			{"team": 1, "type": "Infantry", "x": 500, "y": 850, "count": 60, "facing": [0, -1]}])
	assert_true(DealUnderWay.waited_for(u), "precondition: it waits")
	var foe: Unit = _battle._units.get_child(1)
	foe.position = u.position + Vector2(0, u._formation_local_half_extents().y + 20.0)
	SoldierBodies.seed(foe)
	u._order_response_timer = 0.0
	for _i in range(2):
		await get_tree().physics_frame
	assert_true(u._in_enemy_contact, "precondition: the foe is in contact")
	var timer: float = u.active_leaf().reform_timer
	for _i in range(2):
		await get_tree().physics_frame
	assert_null(u._deal_under_way, "the men no longer wait")
	assert_eq(u.state, Unit.State.FIGHTING, "they fight him")
	assert_eq(u.active_leaf().reform_timer, timer, "and the hold waits for them")
	await _order(u, 44)
	await get_tree().physics_frame
	assert_null(u._deal_under_way, "ordered to re-form in contact, they do not wait")


## A block fresh out of a fight reads as engaged a while longer; one ordered to re-form then waits for
## its places like any other.
func test_a_block_fresh_from_a_fight_waits() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	var due: Array = _due(u)
	u._engaged_linger = Unit.ENGAGED_LINGER
	await get_tree().physics_frame
	assert_true(u.is_engaged(), "precondition: the fight lingers")
	assert_not_null(u._deal_under_way, "it waits")
	await _until_dealt(u)
	assert_eq(_places(u), due, "and the men get their places")
	assert_true(OnHisWay.straight_in(u), "and walk straight to them")


## The hold of a march does not turn the block's places round under men who stand fast.
func test_the_hold_of_a_march_does_not_turn_the_block_while_it_waits() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	u.relational_keeping = false   # a test of the slot grid
	u.reform_before_move = true
	_battle.enqueue_order([u.uid], Vector2(900, 600), -1)
	u._order_response_timer = 0.0
	var angle: float = u.soldier_block_world_angle()
	for _i in range(4):
		await get_tree().physics_frame
	assert_true(u._reform_holding() and DealUnderWay.waited_for(u), "precondition: it holds and waits")
	assert_eq(u.soldier_block_world_angle(), angle, "its places have not turned")
	await _until_dealt(u)
	for _i in range(10):
		await get_tree().physics_frame
	assert_ne(u.soldier_block_world_angle(), angle, "they turn once the men have them")


## That a deal was dropped is kept in a snapshot, and forgotten when the next one begins.
func test_a_dropped_deal_is_remembered_until_the_next() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	_re_form_hold(u)
	assert_true(OnHisWay.straight_in(u), "precondition: men dealt their places walk straight to them")
	DealUnderWay.drop(u)
	assert_false(OnHisWay.straight_in(u), "men whose deal was dropped do not")
	var snap: Dictionary = u.to_snapshot_dict()
	u._deal_dropped = false
	u.apply_snapshot_dict(snap)
	assert_true(u._deal_dropped, "nor after a snapshot")
	await _order(u, 44)
	assert_not_null(u._deal_under_way, "precondition: a new deal begins")
	assert_false(u._deal_dropped, "and the old one is forgotten")
	await _until_dealt(u)
	assert_false(u._deal_dropped, "a deal that ends is not dropped")


## Men who fall in the middle leave every file closed up, and the others the places one go would
## have dealt them, but for those who close up.
func test_men_who_fall_in_the_middle_of_a_deal() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	var due: Array = _due(u)
	await get_tree().physics_frame
	var alive: Array = range(1200)
	for fallen in [900, 415, 0]:
		u._sim_soldier_hp[fallen] = 0.0
		alive.remove_at(fallen)
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, 1197, "precondition: three men fell")
	await get_tree().physics_frame
	assert_not_null(u._deal_under_way, "the deal goes on without them")
	await _until_dealt(u)
	var files := PackedInt32Array()
	for i in alive:
		files.append(due[0][i])
	assert_eq(u._sim_soldier_file, files, "each keeps the file dealt him")
	var stands: Array = []
	var forward: int = 0
	for i in range(1197):
		stands.append(Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i]))
		forward += due[1][alive[i]] - u._sim_soldier_rank[i]
	var full: Array = []
	for f in range(33):
		for r in range(files.count(f)):
			full.append(Vector2i(f, r))
	stands.sort()
	assert_eq(stands, full, "one man to a place and no gap in a file")
	var behind: int = 0
	for fallen in [900, 415, 0]:
		for i in range(1200):
			behind += 1 if due[0][i] == due[0][fallen] and due[1][i] > due[1][fallen] \
					and alive.has(i) else 0
	assert_eq(forward, behind, "and only the men behind the fallen step up")


## A fight, a rout or a square ends the wait.
func test_a_fight_a_rout_and_a_square_drop_the_deal() -> void:
	var u: Unit = await _re_form(1200, 20, 33)
	var deal: DealUnderWay = u._deal_under_way
	assert_true(DealUnderWay.waited_for(u), "precondition: it waits")
	for state in [Unit.State.FIGHTING, Unit.State.ROUTING]:
		u._deal_under_way = deal
		u.state = state
		assert_false(DealUnderWay.waited_for(u), "nobody waits in state %d" % state)
		DealUnderWay.step(u)
		assert_null(u._deal_under_way, "and the deal is dropped")
	u.state = Unit.State.IDLE
	u._deal_under_way = deal
	u.formation_mode = Unit.FORMATION_SQUARE
	DealUnderWay.step(u)
	assert_null(u._deal_under_way, "a square has places of its own")
