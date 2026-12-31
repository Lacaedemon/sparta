class_name DrawsOff
extends RefCounted
## How a troop of horse sets off as it draws off from a charge to charge again (Unit._cycle_charge_tick).


## The pace (wu/s) the riders of `unit` already have the way back, `away` (a unit vector): their mean
## velocity along it, and none if they still press on the other way. The troop goes back at this pace and
## gathers speed from there as a rider does. The pace it charged at was the other way, and with that it
## would ride off ahead of men who start from a stand.
static func pace(unit: Unit, away: Vector2) -> float:
	var sum := Vector2.ZERO
	var men: int = 0
	for i in range(mini(unit._sim_body_vel.size(), unit._sim_soldier_pos.size())):
		if ManReach.alive(unit, i):
			sum += unit._sim_body_vel[i]
			men += 1
	return maxf(0.0, sum.dot(away)) / float(maxi(1, men))
