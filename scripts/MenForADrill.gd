class_name MenForADrill
extends RefCounted
## A unit far from every foe is moved as one mass, with no men of its own (TierTransition). A drill is done
## by men, so one ordered to a drill has them back first, each in his place, and keeps them till it is done.


## Give `u` its men if it is to do a drill now and has none. Nothing for a unit that is busy: it goes on
## with that, and says so (DrillRefusal).
static func call_out(u: Unit, tick: int, battle_seed: int) -> void:
	if u.tier == FormationTier.FAR and DrillRefusal.busy_with(u) == "":
		TierTransition.promote(u, tick, battle_seed, 0.0)


## Whether `u` is at a drill of several parts: opening out, passing its files through each other, or
## widening or narrowing by one. A turn or a wheel is asked after by itself (Unit.is_maneuver_turning).
static func under_way(u: Unit) -> bool:
	return u._explicatio_drill != UnitFormation.ExplicatioDrill.NONE or u.countermarch_variant() >= 0
