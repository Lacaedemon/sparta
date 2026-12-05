class_name SoldierFormedBeside
extends RefCounted
## A unit whose target has broken still fights the formed foes beside it. Its men with a runner in
## their reach strike him (SoldierRoutReach, UnitCombat.strike); the rest of its engaged front strike
## the formed enemy units engaged against it, as they did before the target broke
## (Unit.resolve_soldier_melee).


## The men of `u`'s engaged front who did not strike a runner of `routed` this pass
## (Unit._struck_men) strike the formed enemy units engaged beside `u`, other than `routed`, and
## the interior pass strikes with no man who already struck. Every man who strikes joins
## Unit._struck_men, so the pursuit's pass (SoldierPursuitStrike) does not strike with him again.
static func strike(u: Unit, routed: Unit) -> void:
	var formed: Array[Unit] = []
	for other in u._adjacent_engaged_enemy_units():
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if other != routed and other.state != Unit.State.ROUTING and other.is_engaged() \
				and not other._sim_soldier_pos.is_empty():
			formed.append(other)
	if formed.is_empty():
		return
	var front := PackedInt32Array()
	for i in u.engaged_soldier_indices(u._sim_soldier_pos.size()):
		if not u._struck_men.has(i):
			front.push_back(i)
	var struck := PackedInt32Array()
	SoldierMelee.resolve_men(u, front, formed, PackedVector2Array(), PI, u._struck_men, struck)
	u._struck_men.append_array(struck)
