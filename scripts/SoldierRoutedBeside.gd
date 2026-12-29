class_name SoldierRoutedBeside
extends RefCounted
## The blows of men with a routed foe beside them whom their regiment is not fighting. A regiment
## looks for its foe by where that foe's regiment stands, so once a rout has carried the rest far
## off, a runner left penned among a standing block's men is nobody's target, and nor is one whom a
## block following the rout has caught. The men round him do not ask where his regiment is: whoever
## has him within reach strikes him.


## Whether the men of `unit` strike at any runner beside them: it holds the close tier, where men
## are played one by one, and it stands, fights or follows a rout (follows_a_rout). Men on any other
## march keep marching, as their regiment does past a foe it has no order to fight (Unit._think), and
## riders riding a rout down have their own pass (SoldierPursuitStrike).
static func watches(unit: Unit) -> bool:
	return unit.tier != FormationTier.FAR and not unit._sim_soldier_pos.is_empty() \
			and (unit.state == Unit.State.IDLE or unit.state == Unit.State.FIGHTING \
				or follows_a_rout(unit)) \
			and not SoldierPursuitStep.is_pursuing(unit)


## Whether `unit` is on the move after a routed foe: ordered at it, chasing it, or going at it with
## no march order to obey. Its runners spread out, so its men are among them long before the two
## regiments' centres come close enough for the regiment to stand and fight.
static func follows_a_rout(unit: Unit) -> bool:
	return unit.state == Unit.State.MOVING and unit._target_routing() \
			and (unit.target_enemy != null or not unit.has_move_target \
				or unit.order_mode == Unit.ORDER_CHASE)


## Each of `unit`'s men with a runner in his reach strikes him once his own arm is free
## (SoldierBlowReady), but for those who threw a blow in its melee this tick (Unit._struck_men). It
## runs every tick, as its melee does. Returns whether any man struck.
static func strike(unit: Unit) -> bool:
	if not watches(unit) or not unit.is_inside_tree():
		return false
	var fresh: bool = unit._struck_frame == Engine.get_physics_frames()
	var struck: PackedInt32Array = unit._struck_men if fresh else PackedInt32Array()
	var men: Dictionary = {}
	var routed: Array[Unit] = []
	for node in unit.get_tree().get_nodes_in_group("routers"):
		var foe: Unit = node as Unit
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if foe == null or foe.team == unit.team or foe.state != Unit.State.ROUTING:
			continue
		var near: PackedInt32Array = SoldierRoutReach.men_in_reach(unit, foe)
		if near.is_empty():
			continue
		routed.append(foe)
		for i in near:
			if not struck.has(i):
				men[i] = true
	var strikers := PackedInt32Array(men.keys())
	strikers.sort()   # each man once, in the ranks' own order, whichever runner he was found by
	return SoldierMelee.resolve_men(unit, strikers, routed, PackedVector2Array(), PI, struck)
