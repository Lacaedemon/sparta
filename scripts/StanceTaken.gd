class_name StanceTaken
extends RefCounted
## What a unit lets go of when it is told to take a stance where it stands. Told to hold, to brace or
## to march to contact, it follows no foe who leaves the fight. One it took on of itself, as he came
## within reach, it still fights there but no longer goes after. One it was ordered to attack it keeps.


## The stances in which a unit follows no foe it was not sent against.
const FOLLOW_NOBODY: Array[int] = [Unit.ORDER_HOLD, Unit.ORDER_BRACE, Unit.ORDER_MARCH_TO_CONTACT]


static func by(unit: Unit, stance: int) -> void:
	var sent: bool = unit.current_order != null and unit.current_order.type == Order.Type.ATTACK
	if stance in FOLLOW_NOBODY and not sent:
		unit.target_enemy = null
