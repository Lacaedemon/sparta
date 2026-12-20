extends GutTest
## A block re-formed on other files deals its men places no two of them have to pass each other for
## (UncrossedDeal), and every man walks straight to his.

const PITCH := 18.0
const DEST := Vector2(500, 600)
# Longer than any block here takes to re-form; a cap, not a reading.
const ALL_TICKS := 4000

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A block of `count` men standing on `files` files in normal order, in its own frame.
func _standing(count: int, files: int) -> PackedVector2Array:
	return UnitFormation.file_major_block_slots(UnitFormation.file_ids_in_index_order(
			UnitFormation.file_capacities(count, files)), files, PITCH)


## How many pairs of the men at `here` are dealt places the other way about from where they stand.
func _crossed(here: PackedVector2Array, files: PackedInt32Array, ranks: PackedInt32Array) -> int:
	var out: int = 0
	for i in range(here.size()):
		for j in range(i + 1, here.size()):
			var between := Vector2(files[j] - files[i], ranks[j] - ranks[i])
			out += 1 if (here[j] - here[i]).dot(between) < -0.001 else 0
	return out


func _places(files: PackedInt32Array, ranks: PackedInt32Array) -> Array:
	var out: Array = []
	for i in range(files.size()):
		out.append(Vector2i(files[i], ranks[i]))
	return out


func test_no_two_men_are_dealt_places_past_each_other() -> void:
	for spec in [[150, 10, 21], [150, 10, 6], [60, 10, 30], [150, 15, 11]]:
		var here: PackedVector2Array = _standing(spec[0], spec[1])
		var caps: PackedInt32Array = UnitFormation.file_capacities(spec[0], spec[2])
		var files: PackedInt32Array = UnitFormation.deal_file_ids_by_lateral_order(here, caps)
		var ranks: PackedInt32Array = UnitFormation.deal_ranks_by_depth(here, files)
		assert_gt(_crossed(here, files, ranks), 0, "precondition: the lateral deal crosses some %s" % [
				spec])
		var dealt: Array[PackedInt32Array] = UncrossedDeal.of(here, files, ranks, PITCH, PITCH)
		assert_eq(_crossed(here, dealt[0], dealt[1]), 0, "nobody is sent past another %s" % [spec])
		var before: Array = _places(files, ranks)
		var after: Array = _places(dealt[0], dealt[1])
		before.sort()
		after.sort()
		assert_eq(after, before, "the block has the same places, one man to each %s" % [spec])


## The deal worked out the long way: every pair, pass after pass, until a whole pass changes nothing.
func _every_pair(here: PackedVector2Array, files: PackedInt32Array, ranks: PackedInt32Array) -> Array:
	var out: Array = _places(files, ranks)
	var crossed: bool = true
	while crossed:
		crossed = false
		for i in range(here.size()):
			for j in range(i + 1, here.size()):
				if (here[j] - here[i]).dot(Vector2(out[j] - out[i]) * PITCH) < -0.00001:
					var place: Vector2i = out[i]
					out[i] = out[j]
					out[j] = place
					crossed = true
	return out


## Looking again only at the men who have changed places changes nobody's place: for men in their
## ranks, and for men scattered as a routed block rallies.
func test_the_quick_passes_deal_the_same_places() -> void:
	for spec in [[150, 10, 21], [150, 10, 6], [60, 10, 30], [150, 15, 11], [100, 0, 12]]:
		var here: PackedVector2Array = _standing(spec[0], maxi(1, spec[1]))
		if spec[1] == 0:
			var rng := RandomNumberGenerator.new()
			rng.seed = 5
			for i in range(here.size()):
				here[i] = Vector2(rng.randfn(0.0, 150.0), rng.randfn(0.0, 150.0))
		var caps: PackedInt32Array = UnitFormation.file_capacities(spec[0], spec[2])
		var files: PackedInt32Array = UnitFormation.deal_file_ids_by_lateral_order(here, caps)
		var ranks: PackedInt32Array = UnitFormation.deal_ranks_by_depth(here, files)
		var dealt: Array[PackedInt32Array] = UncrossedDeal.of(here, files, ranks, PITCH, PITCH)
		assert_eq(_places(dealt[0], dealt[1]), _every_pair(here, files, ranks), "the same deal %s" % [spec])


## A man who changed earlier in a pass is looked at again by the men after him in that same pass, as
## when every pair is. In this block, dealt its places at random, leaving that out deals five men
## other places.
func test_a_man_who_has_changed_in_this_pass_is_looked_at_again() -> void:
	var here := PackedVector2Array()
	for at in [[2, 0], [4, 2], [0, 0], [4, 0], [0, 1], [4, 1], [2, 2], [1, 0], [3, 1], [1, 2], [3, 2],
			[3, 0], [1, 1], [2, 1], [0, 2]]:
		here.append(Vector2(at[0], at[1]) * PITCH)
	var files := PackedInt32Array([2, 1, 3, 1, 0, 3, 2, 2, 0, 4, 1, 4, 0, 3, 4])
	var ranks := PackedInt32Array([2, 2, 1, 0, 2, 2, 1, 0, 0, 1, 1, 2, 1, 0, 0])
	var dealt: Array[PackedInt32Array] = UncrossedDeal.of(here, files, ranks, PITCH, PITCH)
	assert_eq(_places(dealt[0], dealt[1]), _every_pair(here, files, ranks), "the same deal")


## Looking at every pair of a corps would stop the game for seconds, so a block over the limit keeps
## the deal it came with, and its men are not taken to have a clear way.
func test_a_block_over_the_limit_keeps_the_deal_it_came_with() -> void:
	for spec in [[UncrossedDeal.MOST_MEN, true], [UncrossedDeal.MOST_MEN + 1, false], [8000, false]]:
		var here: PackedVector2Array = _standing(spec[0], 20)
		var files: PackedInt32Array = UnitFormation.deal_file_ids_by_lateral_order(here,
				UnitFormation.file_capacities(spec[0], 33))
		var ranks: PackedInt32Array = UnitFormation.deal_ranks_by_depth(here, files)
		var dealt: Array[PackedInt32Array] = UncrossedDeal.of(here, files, ranks, PITCH, PITCH)
		assert_eq(dealt != [files, ranks], spec[1], "set right %s" % [spec])
	var big: Unit = await _re_form(UncrossedDeal.MOST_MEN + 1, 21)
	await get_tree().physics_frame
	assert_true(big._reform_holding(), "precondition: it re-forms first")
	assert_false(UncrossedDeal.walked(big), "and its men are not sent straight in")


## `count` Spearmen in normal order ordered from 10 files onto `files`, 40 ticks after the battle
## starts; the order is given when this returns.
func _re_form(count: int, files: int) -> Unit:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": count,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 10}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, files)
	return u


## 150 men onto 21 files, whose old deal sent men past each other along the ranks; 60 men onto 30,
## some of whom once went round the block's flank and came in at the wrong end of a full rank; and
## 150 onto 6, where a man comes in beside the man of his file he is to stand next to.
func test_a_re_formed_block_marches_with_every_man_on_a_place_it_was_dealt() -> void:
	for spec in [[150, 21], [60, 30], [150, 6]]:
		var u: Unit = await _re_form(spec[0], spec[1])
		for _i in range(10):
			await get_tree().physics_frame
		assert_true(u._reform_holding(), "precondition: it re-forms first %s" % [spec])
		var dealt: Array = _places(u._sim_soldier_file, u._sim_soldier_rank)
		for _t in range(ALL_TICKS):
			await get_tree().physics_frame
			if u.has_move_target:
				break
		assert_true(u.has_move_target, "the block marches %s" % [spec])
		assert_true(u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE),
				"with every man on his place %s" % [spec])
		var held: Array = _places(u._sim_soldier_file, u._sim_soldier_rank)
		held.sort()
		dealt.sort()
		assert_eq(held, dealt, "and the places are those it was dealt, one man to each %s" % [spec])
		_battle.free()
		_battle = null
		await get_tree().physics_frame
