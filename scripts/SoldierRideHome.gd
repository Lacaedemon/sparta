class_name SoldierRideHome
extends RefCounted
## How a rider rides back to his place from a chase (SoldierPursuitStep.riding_back), read off his own
## state: at the canter, facing the way he rides, until he comes up to his place and turns his horse
## to the troop's front. The US Cavalry Drill Regulations of 1916 (par. 561) have the rally "always
## executed at a very rapid gait", and Xenophon has horse who pursue and retreat at the gallop come
## through with the least harm (On the Cavalry Commander 8.24). That the gait is the canter rather
## than the full gallop is the sim's choice: these horses have galloped already.


## Whether rider `i` of `unit` is on his way home now: back from a chase, not off after a runner
## again, and done pulling up.
static func riding_home(unit: Unit, i: int) -> bool:
	return unit.is_cavalry and SoldierPursuitStep.riding_back(unit, i) and not SoldierPursuitStep.chasing(unit, i) \
			and not unit.pulling_up(i)


## The pace man `i` of `unit` closes on his place at: the canter (Unit.canter_speed) on his way home,
## else the trot (Unit.jog_speed), which a type with no canter keeps.
static func pace(unit: Unit, i: int) -> float:
	return maxf(unit.jog_speed, unit.canter_speed) if riding_home(unit, i) else unit.jog_speed


## The facing after `delta` of a rider on his way home who faces `now`, moves at `vel` and has `left`
## (world units) to ride to his place: he turns his horse, no faster than `turn` (radians a second),
## the way he rides, and within `turn_in` of his place to the troop's `front`.
static func heading(now: Vector2, vel: Vector2, left: float, front: Vector2, turn_in: float,
		delta: float, turn: float = Unit.TURN_RATE) -> Vector2:
	var way: Vector2 = front
	if left > turn_in:
		if vel.length_squared() <= SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED:
			return now   # halted on his way, he keeps looking the way he looked
		way = vel
	return DuplicatioMarch.turn_toward(now, way, turn * delta)
