extends GutTest
## Body contact between the men of a block keeping on its men (SoldierBodies.step, closing_on):
## a man cannot walk into the man he dresses on, so a push from outside the block does not drive
## one into the other.

const DT := 1.0 / 60.0
const NONE := SoldierKeepingPlan.NONE
## A friendly block pressing on the flank (SoldierSteering.STEER_STRENGTH, its full-overlap push).
const PUSH: float = SoldierSteering.STEER_STRENGTH


## One rank of four files facing +y, standing unordered and keeping on its men (`ranks` of them).
func _rank(ranks: int = 1) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 4 * ranks
	u.frontage_override = 4
	add_child_autofree(u)
	u.uid = 31
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


## Pushes man `pushed` of `u` at PUSH toward man `toward` for `ticks` steps (the steering a
## friendly block's overlap writes each tick), and returns the least distance between the two.
func _pressed(u: Unit, pushed: int, toward: int, ticks: int) -> float:
	var least: float = INF
	for _t in range(ticks):
		var dir: Vector2 = (u._sim_soldier_pos[toward] - u._sim_soldier_pos[pushed]).normalized()
		u._sim_steer.fill(Vector2.ZERO)
		u._sim_steer[pushed] = dir * PUSH
		SoldierBodies.step(u, DT)
		least = minf(least, u._sim_soldier_pos[pushed].distance_to(u._sim_soldier_pos[toward]))
	return least


## A man and the man he dresses on, in the front rank (`behind` false: a file leader) or behind it.
func _dressing_pair(u: Unit, behind: bool = false) -> Vector2i:
	var n: int = u.soldiers
	var k: Dictionary = SoldierKeeping.targets(u, n)
	for i in range(n):
		if k["dressers"][i] != NONE and (k["leaders"][i] != NONE) == behind:
			return Vector2i(i, k["dressers"][i])
	return Vector2i(-1, -1)


func test_a_standing_block_with_nothing_on_it_stands() -> void:
	var u := _rank()
	assert_true(u.keeps_relationally(4), "setup: the block keeps on its men")
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for _t in range(120):
		SoldierBodies.step(u, DT)
	for i in range(4):
		assert_almost_eq(u._sim_soldier_pos[i].distance_to(stood[i]), 0.0, 1e-4,
				"man %d stands where he stood" % i)


func test_a_man_pushed_onto_the_man_he_dresses_on_stops_at_his_body() -> void:
	var u := _rank()
	assert_true(u.keeps_relationally(4), "setup: the block keeps on its men")
	var pair: Vector2i = _dressing_pair(u)
	assert_true(pair.x >= 0, "setup: a man dresses on another")
	var contact: float = SoldierBodies.standoff_min_sep(u)
	var least: float = _pressed(u, pair.x, pair.y, 300)
	# He may close one tick's push past the contact distance before the contact reads him.
	assert_gt(least, contact - PUSH * DT,
			"pressed toward him, he stops at the contact distance (%.2f of %.2f wu)" % [least, contact])


func test_a_man_behind_the_front_pushed_onto_the_man_who_dresses_on_him_stops_at_his_body() -> void:
	# Behind the front rank, the man who dresses on him stands across the front where his own
	# file leader does (SoldierKeeping.places), so he does not give way: the pushed man's body
	# stands against him.
	var u := _rank(2)
	assert_true(u.keeps_relationally(8), "setup: the block keeps on its men")
	var pair: Vector2i = _dressing_pair(u, true)
	assert_true(pair.x >= 0, "setup: a man of the second rank dresses on another")
	var contact: float = SoldierBodies.standoff_min_sep(u)
	var least: float = _pressed(u, pair.y, pair.x, 300)
	assert_gt(least, contact - PUSH * DT,
			"pressed toward the man dressing on him, he stops at the contact distance (%.2f of %.2f wu)"
			% [least, contact])


func test_a_man_pushed_onto_the_man_who_dresses_on_him_is_given_way_to() -> void:
	# In the front rank that man keeps on him and carries his motion, so the two do not close.
	var u := _rank()
	var pair: Vector2i = _dressing_pair(u)
	var contact: float = SoldierBodies.standoff_min_sep(u)
	var least: float = _pressed(u, pair.y, pair.x, 300)
	assert_gt(least, contact - PUSH * DT,
			"pressed toward the man dressing on him, the two stay apart (%.2f of %.2f wu)" % [least, contact])
