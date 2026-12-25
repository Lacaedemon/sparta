class_name RidersFallIn
extends RefCounted
## Riders back from a chase fall in as they come, not each at his old place. The US Cavalry Drill
## Regulations of 1916 define the rally as "the rapid grouping behind the leader of the elements of a
## command, without reference to their previous situation or formation", in order of arrival, and have
## troopers scattered in a pursuit (par. 565) keep on the alert for it. The regulations do not say
## which open place each man comes to. Here two riders on their way back change places when both
## choose to, as two men who block each other do (NeighboursTrade): riders whose routes would cross
## change, and of two who ride in one behind the other the first rides on to the farther place, so the
## second has no need to come through him.
##
## A troop told to keep its men's own places rides back to those instead (Unit.rally_deal OWN).


## How much more a long ride counts than a short one when two riders weigh a change of places: a ride
## of length d counts as d to this power. At 1 only the two rides' summed length counts, and two men
## riding in one behind the other have no reason to change; the higher it is, the more the first man
## in takes the far place, and at 2 they do so even where their routes then cross. Tuned on the
## partial-chase clip: at 1.2 no seed of it crosses and the riders are back sooner than at 1.
const LONG_RIDE_POWER: float = 1.2


## Let the riders of `unit` riding back from a chase change places, once a reaction time
## (Unit.rout_reaction_ticks). Nobody's place changes but theirs: a comrade still riding a runner down
## keeps his until he turns back, and the troop's leader always keeps his own.
static func step(unit: Unit, power: float = LONG_RIDE_POWER) -> void:
	var n: int = unit.soldiers
	if not unit.is_cavalry or unit._sim_riding_back.size() != n or unit._sim_soldier_pos.size() != n \
			or unit.rally_deal != Unit.RallyDeal.STAND or unit.in_square() \
			or unit._effective_file_major_reform() \
			or SoldierFlight.tick % unit.rout_reaction_ticks() != 0:
		return
	var back: PackedInt32Array = _on_their_way(unit, n)
	if back.size() < 2:
		return
	var places: PackedVector2Array = unit.formation_slots(n, true, false)   # deals new ones first
	if places.size() != n:
		return
	var pick: PackedInt32Array = picks(unit.to_slot_frame(unit._sim_soldier_pos), places, back, power)
	unit.hold_row_places()
	unit._sim_soldier_row_slot = NeighboursTrade.agreed(unit._sim_soldier_row_slot, pick)


## Those of `unit`'s first `n` riders who ride back from a chase, the troop's leader left out.
static func _on_their_way(unit: Unit, n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var leader: int = SoldierTakeUp._ilarch(unit, n)
	for i in range(n):
		if i != leader and SoldierPursuitStep.riding_back(unit, i) \
				and not SoldierPursuitStep.chasing(unit, i):
			out.append(i)
	return out


## The comrade each man would change places with, or -1: of the riders `back` on their way, the one
## with whom the change saves the most on the two rides taken together, a ride counting as its length
## to the `power`. Of two alike, the first in `back`. No man's pick reads another's.
static func picks(here: PackedVector2Array, places: PackedVector2Array, back: PackedInt32Array,
		power: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(here.size())
	out.fill(-1)
	var now := PackedFloat64Array()
	var most := PackedFloat64Array()
	for i in back:
		now.append(_ride(here[i], places[i], power))
		most.append(0.01)   # wu: less than this is rounding, and would change back and forth
	for a in range(back.size()):
		var i: int = back[a]
		for b in range(a + 1, back.size()):   # what a change saves is the same read from either man
			var j: int = back[b]
			var saved: float = now[a] + now[b] - _ride(here[i], places[j], power) \
					- _ride(here[j], places[i], power)
			if saved > most[a]:
				most[a] = saved
				out[i] = j
			if saved > most[b]:
				most[b] = saved
				out[j] = i
	return out


static func _ride(from: Vector2, to: Vector2, power: float) -> float:
	return pow(from.distance_to(to), power)
