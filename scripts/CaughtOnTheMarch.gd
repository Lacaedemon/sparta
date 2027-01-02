class_name CaughtOnTheMarch
extends RefCounted
## A regiment that a foe falls upon while it marches turns on him, and takes up its march again when he
## is gone. So Caesar's men "faced about" when the Boii and Tulingi came at their open flank as they
## followed the Helvetii (Gallic War 1.25). One whose order is to get away from a foe keeps going: it was
## fighting as it got the order, or the way leads off from the nearest foe it sees.


## Called each tick before `unit` acts, once it is known whether a foe is at hand (_in_enemy_contact): as it
## takes up an order to march, whether that order is to get away from a foe.
static func note(unit: Unit) -> void:
	if not unit.has_move_target:
		unit._marches_to = Vector2.INF
	elif unit._marches_to != unit.move_target:
		unit._marches_to = unit.move_target
		unit._leaves_a_foe = unit.is_engaged() or unit._in_enemy_contact or _leads_away(unit)


## Whether the way to go leads off from the nearest foe `unit` sees, who stands behind it as it sets out.
static func _leads_away(unit: Unit) -> bool:
	var foe: Unit = UnitTargeting.nearest_enemy_to(unit, unit.position, unit.sight_range, false, false,
			unit._enemy_is_perceived)
	return foe != null and (unit.move_target - unit.position).dot(foe.position - unit.position) < 0.0


static func turns_on_him(unit: Unit) -> bool:
	return not unit._leaves_a_foe
