extends GutTest
## A man falls in the very tick a reserve joins his unit: what the unit holds for each of its own men
## (his chase, his way in a rout) has no entry yet for the newcomers, and must still close up over
## the dead man, or every mark after his shifts onto his neighbour (SoldierMelee.reap).

const HOST := 6
const RESERVE := 4


func _troop(count: int, at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = 1
	u.is_cavalry = true
	add_child_autofree(u)
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_facing.resize(count)
	return u


## A troop of HOST riders, each facing a way of his own, whom RESERVE more have just joined.
func _joined() -> Unit:
	var u := _troop(HOST, Vector2(500, 500))
	for i in range(HOST):
		u._sim_soldier_facing[i] = _way(i)
	u.append_soldier_bodies(_troop(RESERVE, Vector2(500, 200)))
	u.max_soldiers = HOST + RESERVE
	u.soldiers = HOST + RESERVE
	assert_eq(u._sim_soldier_pos.size(), HOST + RESERVE, "setup: the reserve has joined")
	return u


## A way for man `i` alone.
func _way(i: int) -> Vector2:
	return Vector2.RIGHT.rotated(0.5 * i)


## Man 1 of the host and man 1 of the reserve fall.
func _two_fall(u: Unit) -> void:
	u._sim_soldier_hp[1] = 0.0
	u._sim_soldier_hp[HOST + 1] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), HOST + RESERVE - 2, "setup: both are gone")


func test_each_rider_keeps_his_own_chase() -> void:
	var u := _joined()
	u._sim_riding_back = PackedByteArray([0, 1, 0, 0, 1, 0])
	for i in range(HOST):
		u._sim_chase_dir.push_back(_way(i) if i in [1, 3] else Vector2.ZERO)
		u._sim_chase_seen.push_back(Vector2(i, 0))
		u._sim_rounds.push_back(Vector2(0, i))
	_two_fall(u)
	assert_eq(u._sim_riding_back, PackedByteArray([0, 0, 0, 1, 0]), "rider 4 still rides back")
	assert_eq(u._sim_chase_dir, PackedVector2Array(
			[Vector2.ZERO, Vector2.ZERO, _way(3), Vector2.ZERO, Vector2.ZERO]), "rider 3 still chases")
	assert_eq(u._sim_chase_seen, PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(3, 0),
			Vector2(4, 0), Vector2(5, 0)]), "each remembers where he saw his own man")
	assert_eq(u._sim_rounds, PackedVector2Array([Vector2(0, 0), Vector2(0, 2), Vector2(0, 3),
			Vector2(0, 4), Vector2(0, 5)]), "and the corner he goes round on his way back")
	assert_eq(u._sim_soldier_facing.size(), HOST + RESERVE - 2, "the facings close up with them")
	for i in range(2, HOST):
		assert_eq(u._sim_soldier_facing[i - 1], _way(i), "rider %d faces his own way" % i)


func test_each_man_keeps_his_own_way_in_a_rout() -> void:
	var u := _joined()
	for i in range(HOST):
		u._sim_flight_dir.push_back(_way(i))
	u._sim_is_cornered = PackedByteArray([0, 1, 0, 1, 0, 0])
	u._sim_pulling_up = PackedByteArray([0, 1, 1, 0, 0, 1])
	u._sim_touching_foe = PackedByteArray([1, 0, 0, 0, 1, 0])
	_two_fall(u)
	assert_eq(u._sim_flight_dir, PackedVector2Array([_way(0), _way(2), _way(3), _way(4), _way(5)]))
	assert_eq(u._sim_is_cornered, PackedByteArray([0, 0, 1, 0, 0]))
	assert_eq(u._sim_pulling_up, PackedByteArray([0, 1, 0, 0, 1]))
	assert_eq(u._sim_touching_foe, PackedByteArray([1, 0, 0, 1, 0]))


func test_a_unit_that_holds_none_of_these_takes_none_on() -> void:
	var u := _joined()
	_two_fall(u)
	assert_true(u._sim_riding_back.is_empty() and u._sim_chase_dir.is_empty() \
			and u._sim_flight_dir.is_empty() and u._sim_pulling_up.is_empty())
