class_name SoldierFlightOwn
extends RefCounted
## Each routed man's own way of running, when his unit leaves it to him (SoldierFlight.Follow.EACH,
## SoldierFlight.Refuge.EACH). He makes up his mind once, as he breaks, and keeps to it until his
## unit rallies: whether he goes with the crowd, falls in behind a comrade or runs on his own, and
## whether he makes for his camp or for the nearest friends.
##
## Sources. The men of one beaten army did not all do the same: after Delium "some made for Delium
## and the sea, some for Oropus, and others for Mount Parnes" (Thucydides 4.96.7). No source says
## how many did which, so the shares below are equal: the reading that favours none of them.
##
## The draws come from the battle's own seeded stream (Replay.rng), so a replay gives the same men
## the same minds, and they are saved with the battle. A unit whose reading is fixed draws nothing.

## The readings a man can draw, in the order of his unit's shares (Unit.rout_follow_shares,
## Unit.rout_refuge_shares).
const FOLLOWS: Array[int] = [SoldierFlight.Follow.HERD, SoldierFlight.Follow.COLUMN,
		SoldierFlight.Follow.ALONE]
const REFUGES: Array[int] = [SoldierFlight.Refuge.EDGE, SoldierFlight.Refuge.LINES]
## A man's two readings are kept in one byte: his refuge times this, plus his way with the crowd.
const REFUGE_STEP: int = 8


## Whether `unit` leaves either reading to its men.
static func each_draws(unit: Unit) -> bool:
	return unit.rout_follow == SoldierFlight.Follow.EACH \
			or unit.rout_refuge == SoldierFlight.Refuge.EACH


## Let every man of `unit`'s first `n` who has not made up his mind yet do so
## (Unit._sim_flight_own). Both draws are made for each man, so a unit that fixes one reading leaves
## his other one as it was.
static func make_up_minds(unit: Unit, n: int) -> void:
	if not each_draws(unit):
		return
	var have: int = unit._sim_flight_own.size()
	if have == n:
		return
	unit._sim_flight_own.resize(n)
	for i in range(have, n):
		var follow: int = pick(FOLLOWS, unit.rout_follow_shares, Replay.rng.randf())
		var refuge: int = pick(REFUGES, unit.rout_refuge_shares, Replay.rng.randf())
		unit._sim_flight_own[i] = refuge * REFUGE_STEP + follow


## The reading of `readings` that `roll` (0 to 1) falls on, each as wide as its share in `shares`;
## the first when no share is above zero.
static func pick(readings: Array[int], shares: PackedFloat64Array, roll: float) -> int:
	var total: float = 0.0
	for s in shares:
		total += maxf(s, 0.0)
	var left: float = roll * total
	var last: int = readings[0]
	for k in range(mini(readings.size(), shares.size())):
		if shares[k] <= 0.0:
			continue
		last = readings[k]
		left -= shares[k]
		if left < 0.0:
			return last
	return last


## How man `i` of `unit` takes his line from the comrades he sees ahead (SoldierFlight.Follow).
static func follow(unit: Unit, i: int) -> int:
	if unit.rout_follow != SoldierFlight.Follow.EACH:
		return unit.rout_follow
	return unit._sim_flight_own[i] % REFUGE_STEP if _decided(unit, i) \
			else SoldierFlight.Follow.HERD


## The refuge man `i` of `unit` makes for (SoldierFlight.Refuge). With no such man (-1), as for a
## unit too far off to have men, his camp.
static func refuge(unit: Unit, i: int) -> int:
	if unit.rout_refuge != SoldierFlight.Refuge.EACH:
		return unit.rout_refuge
	@warning_ignore("integer_division")
	return unit._sim_flight_own[i] / REFUGE_STEP if _decided(unit, i) \
			else SoldierFlight.Refuge.EDGE


static func _decided(unit: Unit, i: int) -> bool:
	return i >= 0 and i < unit._sim_flight_own.size()
