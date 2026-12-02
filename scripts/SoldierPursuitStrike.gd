class_name SoldierPursuitStrike
extends RefCounted
## The blows of riders riding a rout down (SoldierPursuitStep).


## Each of `unit`'s riders riding a runner down (SoldierPursuitStep.chasing) strikes the routed men
## of any routed foe within his reach, as a fighting rank does (SoldierMelee.resolve_men), whatever
## his unit's state. The pass runs on the tick the unit's cooldown (Unit._attack_cd) comes round,
## as its melee pass does (UnitCombat.strike); a rider that melee pass struck with this tick
## (Unit._struck_men, the men in reach of a routed target, or the engaged pick against a formed one)
## does not strike again, and every other rider with a runner in reach does. Returns whether any
## rider struck at a runner, so the caller arms the next cooldown.
static func strike(unit: Unit) -> bool:
	if not SoldierPursuitStep.is_pursuing(unit) or unit._sim_soldier_pos.is_empty():
		return false
	var struck := PackedInt32Array()
	if unit._struck_frame == Engine.get_physics_frames():
		struck = unit._struck_men
	var men := PackedInt32Array()
	for i in range(unit._sim_soldier_pos.size()):
		if SoldierPursuitStep.chasing(unit, i) and not struck.has(i):
			men.push_back(i)
	if men.is_empty():
		return false
	var defenders: Array[Unit] = []
	for foe in SoldierCornered.foes_near(unit, unit.position,
			unit.soldier_reach() + SoldierCornered._spread(unit)):
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if foe.state == Unit.State.ROUTING:
			defenders.append(foe)
	return SoldierMelee.resolve_men(unit, men, defenders)
