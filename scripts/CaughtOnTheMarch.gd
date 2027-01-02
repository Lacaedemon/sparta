class_name CaughtOnTheMarch
extends RefCounted
## A regiment that a foe falls upon while it marches turns on him, and takes up its march again when he
## is gone. So Caesar's men "faced about" when the Boii and Tulingi came at their open flank as they
## followed the Helvetii (Gallic War 1.25). One that was fighting as it got its order leaves the fight.


## Called each tick before `unit` acts, once it is known whether a foe is at hand (_in_enemy_contact): as it
## takes up an order to march, whether it has to leave a fight for it.
static func note(unit: Unit) -> void:
	if not unit.has_move_target:
		unit._marches_to = Vector2.INF
	elif unit._marches_to != unit.move_target:
		unit._marches_to = unit.move_target
		unit._leaves_a_fight = unit.is_engaged() or unit._in_enemy_contact


static func turns_on_him(unit: Unit) -> bool:
	return not unit._leaves_a_fight
