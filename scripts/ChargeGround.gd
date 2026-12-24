class_name ChargeGround
extends RefCounted
## Whether a unit has come near enough to run in (Unit.charge_distance). Closing on a foe it is
## judged off the men: they start their charge when the nearest of them stands that near the nearest
## foe man, wherever the two regiments' centres stand. A deep block's centre is still hundreds of wu
## from its foe's when its front rank reaches his, so judged off the centres it walked all the way in.


## Whether `u`, on its way to `point`, runs now. `foe` is the unit it closes on there, null for any
## other way. A way to no foe, and a pair with no men to read or with a side that routs
## (Unit._reads_pair_off_men), is measured from the regiment to the point.
static func reached(u: Unit, point: Vector2, foe: Unit) -> bool:
	if foe != null and u._reads_pair_off_men(foe):
		return ManReach.any_within(u, foe, u.charge_distance)
	return u.position.distance_squared_to(point) <= u.charge_distance * u.charge_distance
