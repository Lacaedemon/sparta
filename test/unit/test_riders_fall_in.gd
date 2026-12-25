extends GutTest
## Riders back from a chase fall in as they come (RidersFallIn): two on their way back whose routes
## would cross change places, and of two in one line the first in rides on to the farther place.


const COUNT := 12

var _tick: int


func before_each() -> void:
	_tick = SoldierFlight.tick
	SoldierFlight.tick = 0   # a tick on which the riders look round


func after_each() -> void:
	SoldierFlight.tick = _tick


func _troop() -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.is_cavalry = true
	u.max_soldiers = COUNT
	u.soldiers = COUNT
	u.position = Vector2(500.0, 500.0)
	u.facing = Vector2.UP
	SoldierBodies.seed(u)
	u._sim_riding_back = PackedByteArray()
	u._sim_riding_back.resize(COUNT)
	return u


## Send rider `i` of `u` riding back to his place from `off` beyond it.
func _away(u: Unit, i: int, at: Vector2) -> void:
	u._sim_soldier_pos[i] = at
	u._sim_riding_back[i] = 1


## Two riders who are not the troop's leader, on places side by side in the front rank.
func _pair(u: Unit) -> PackedInt32Array:
	var places: PackedVector2Array = u.soldier_world_slots(COUNT)
	var leader: int = SoldierTakeUp._ilarch(u, COUNT)
	var out := PackedInt32Array()
	for i in range(COUNT):
		if i != leader and out.size() < 2 \
				and (out.is_empty() or absf(places[i].y - places[out[0]].y) < 0.01):
			out.append(i)
	return out


func test_two_riders_whose_routes_cross_change_places() -> void:
	var u: Unit = _troop()
	var places: PackedVector2Array = u.soldier_world_slots(COUNT)
	var men: PackedInt32Array = _pair(u)
	var a: int = men[0]
	var b: int = men[1]
	_away(u, a, places[b] + Vector2(0.0, -300.0))
	_away(u, b, places[a] + Vector2(0.0, -300.0))
	RidersFallIn.step(u)
	var now: PackedVector2Array = u.soldier_world_slots(COUNT)
	assert_almost_eq(now[a].distance_to(places[b]), 0.0, 0.01, "each rides straight in")
	assert_almost_eq(now[b].distance_to(places[a]), 0.0, 0.01, "each rides straight in")
	for i in range(COUNT):
		if i != a and i != b:
			assert_almost_eq(now[i].distance_to(places[i]), 0.0, 0.01, "rider %d keeps his" % i)
	RidersFallIn.step(u)
	assert_almost_eq(u.soldier_world_slots(COUNT)[a].distance_to(places[b]), 0.0, 0.01,
			"they do not change back")


func test_riders_ride_back_to_their_own_places_when_the_troop_keeps_them() -> void:
	var u: Unit = _troop()
	u.rally_deal = Unit.RallyDeal.OWN
	var places: PackedVector2Array = u.soldier_world_slots(COUNT)
	var men: PackedInt32Array = _pair(u)
	_away(u, men[0], places[men[1]] + Vector2(0.0, -300.0))
	_away(u, men[1], places[men[0]] + Vector2(0.0, -300.0))
	RidersFallIn.step(u)
	assert_eq(u.soldier_world_slots(COUNT), places, "nobody changes")


func test_the_leader_and_a_rider_still_chasing_keep_their_places() -> void:
	var u: Unit = _troop()
	var places: PackedVector2Array = u.soldier_world_slots(COUNT)
	var leader: int = SoldierTakeUp._ilarch(u, COUNT)
	var men: PackedInt32Array = _pair(u)
	_away(u, leader, places[men[0]] + Vector2(0.0, -300.0))
	_away(u, men[0], places[leader] + Vector2(0.0, -300.0))
	RidersFallIn.step(u)
	assert_eq(u.soldier_world_slots(COUNT), places, "the leader is alone the troop's")
	_away(u, men[1], places[men[0]] + Vector2(0.0, -300.0))
	u._sim_chase_dir.resize(COUNT)
	u._sim_chase_dir[men[1]] = Vector2.UP
	RidersFallIn.step(u)
	assert_eq(u.soldier_world_slots(COUNT), places, "one still riding a runner down is not back")


func test_the_first_in_rides_on_to_the_farther_of_two_places() -> void:
	var here := PackedVector2Array([Vector2(100.0, 0.0), Vector2(160.0, 0.0)])
	var places := PackedVector2Array([Vector2(40.0, 0.0), Vector2(0.0, 0.0)])
	var back := PackedInt32Array([0, 1])
	assert_eq(RidersFallIn.picks(here, places, back, RidersFallIn.LONG_RIDE_POWER),
			PackedInt32Array([1, 0]), "the near man leaves the near place to the man behind him")
	assert_eq(RidersFallIn.picks(here, places, back, 1.0), PackedInt32Array([-1, -1]),
			"by the length of the rides alone neither has a reason to change")
	places = PackedVector2Array([Vector2(0.0, 0.0), Vector2(40.0, 0.0)])
	assert_eq(RidersFallIn.picks(here, places, back, RidersFallIn.LONG_RIDE_POWER),
			PackedInt32Array([-1, -1]), "and once so dealt they stay")


func test_no_riders_pick_hangs_on_anothers() -> void:
	var here := PackedVector2Array([Vector2(0.0, 0.0), Vector2(40.0, 0.0), Vector2(80.0, 0.0)])
	var places := PackedVector2Array([Vector2(80.0, 200.0), Vector2(40.0, 200.0), Vector2(0.0, 200.0)])
	var all: PackedInt32Array = RidersFallIn.picks(here, places, PackedInt32Array([0, 1, 2]), 1.2)
	assert_eq(all, PackedInt32Array([2, 0, 0]), "two may pick the same man; only 0 and 2 agree")
	var turned: PackedInt32Array = RidersFallIn.picks(here, places, PackedInt32Array([2, 1, 0]), 1.2)
	assert_eq(turned[0], 2, "the order they are read in does not change who agrees")
	assert_eq(turned[2], 0, "the order they are read in does not change who agrees")
