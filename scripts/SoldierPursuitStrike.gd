class_name SoldierPursuitStrike
extends RefCounted
## The blows of riders riding a rout down (SoldierPursuitStep).


## Each of `unit`'s riders riding a runner down (SoldierPursuitStep.chasing) strikes the routed men
## of any routed foe within his reach, as a fighting rank does (SoldierMelee.resolve_men), whatever
## his unit's state. A rider in this tick's engaged pick (Unit.engaged_soldier_indices' cache)
## strikes with the unit's melee pass instead (UnitCombat.strike), so he does not strike twice; the
## two passes also share the unit's cooldown (Unit._attack_cd). Returns whether any rider struck,
## so the caller arms the next cooldown.
static func strike(unit: Unit) -> bool:
	if not SoldierPursuitStep.is_pursuing(unit) or unit._sim_soldier_pos.is_empty():
		return false
	var picked := PackedInt32Array()
	if unit._engaged_indices_cache_frame == Engine.get_physics_frames() \
			and unit._engaged_indices_cache_engaged:
		picked = unit._engaged_indices_cache
	var men := PackedInt32Array()
	for i in range(unit._sim_soldier_pos.size()):
		if SoldierPursuitStep.chasing(unit, i) and not picked.has(i):
			men.push_back(i)
	if men.is_empty():
		return false
	var defenders: Array[Unit] = []
	for foe in SoldierCornered.foes_near(unit, unit.position,
			unit.soldier_reach() + SoldierCornered._spread(unit)):
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if foe.state == Unit.State.ROUTING:
			defenders.append(foe)
	SoldierMelee.resolve_men(unit, men, defenders)
	return true
