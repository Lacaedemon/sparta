class_name SoldierPursuitStep
extends RefCounted
## Horse riding a router down, rider by rider. A rider under an order to pursue (SoldierTakeUp)
## rides at the nearest routed man he sees, looking round once a reaction time
## (Unit.rout_reaction_ticks) on a battle tick of his own (SoldierFlight.tick), while he sees one
## (Unit._sim_chase_dir not ZERO), and strikes the routed men in his reach (SoldierPursuitStrike). A
## rider who sees none keeps to his order, on his place in the ranks (SoldierBodies.step). At Cannae
## the Numidian horse cut most of the fleeing Roman cavalry down (Polybius 3.116); riding at the
## nearest is the sim's choice. Foot follow a rout in their ranks (SoldierFootPursuit).


## Whether any rider of `unit` is riding at a routed man he sees. Read off the men.
static func is_pursuing(unit: Unit) -> bool:
	if not unit.is_cavalry:
		return false
	for way in unit._sim_chase_dir:
		if way != Vector2.ZERO:
			return true
	return false


## Whether rider `i` of `unit` is riding at a routed man he sees.
static func chasing(unit: Unit, i: int) -> bool:
	return i < unit._sim_chase_dir.size() and unit._sim_chase_dir[i] != Vector2.ZERO


## Whether rider `i` of `unit` rides back to his place from a chase (Unit._sim_riding_back).
static func riding_back(unit: Unit, i: int) -> bool:
	return i < unit._sim_riding_back.size() and unit._sim_riding_back[i] != 0


## The pace rider `i` of `unit` takes up his place at: the canter (Unit.canter_speed) while he rides
## back from a chase, else the trot (Unit.jog_speed). The US Cavalry Drill Regulations of 1916 (par.
## 561) have the rally "always executed at a very rapid gait", and Xenophon has horse who "pursue and
## retreat at the gallop" come through with the least harm (On the Cavalry Commander 8.24). Which of
## the two quicker gaits it is, is the sim's choice: these horses have galloped already.
static func pace_to_place(unit: Unit, i: int) -> float:
	if riding_back(unit, i) and not chasing(unit, i):
		return maxf(unit.jog_speed, unit.canter_speed)   # a type with no canter keeps its jog
	return unit.jog_speed


## Whether any rider of `unit` is away on a chase: riding a runner down, or riding back from one.
static func any_away(unit: Unit) -> bool:
	return is_pursuing(unit) or unit._sim_riding_back.has(1)


## Whether rider `i` of `unit` stands in his place: his place in `slots` lies under his own horse,
## within his body's radius (Unit.soldier_body_radius) of him, the contact distance of the body sim.
static func on_his_place(unit: Unit, i: int, slots: PackedVector2Array) -> bool:
	var reach: float = unit.soldier_body_radius()
	return unit._sim_soldier_pos[i].distance_squared_to(slots[i]) <= reach * reach


## Each of `unit`'s first `n` riders riding back from a chase who now stands in his place (on
## `slots`) is back: he no longer rides back. Returns whether any rider is still away (any_away).
static func come_back(unit: Unit, n: int, slots: PackedVector2Array) -> bool:
	if unit._sim_riding_back.is_empty():
		return is_pursuing(unit)
	if unit._sim_riding_back.size() != n:
		unit._sim_riding_back.resize(n)   # a rider added since the chase began rode in no chase
	var back: int = 0
	for i in range(n):
		if unit._sim_riding_back[i] != 0 and not chasing(unit, i) and on_his_place(unit, i, slots):
			unit._sim_riding_back[i] = 0
		back += unit._sim_riding_back[i]
	if back == 0:
		unit._sim_riding_back = PackedByteArray()
	return any_away(unit)


## Step those of `unit`'s first `n` riders who are riding a routed man down by `delta`; `guard`
## as SoldierFlightStep.step's. The others are stepped on their places (SoldierBodies.step).
static func step(unit: Unit, n: int, guard: Dictionary, delta: float) -> void:
	var accel: float = maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var mass: float = unit.combat_profile()["mass"]
	var top: float = unit.move_speed
	var cap_floor: float = top * unit.superphysical_speed_frac
	var field: PathField = PathField.active
	var contact: PackedVector2Array = SoldierBodies.standoff_free(unit, n, cap_floor)
	for i in range(n):
		if not chasing(unit, i):
			continue
		var pos: Vector2 = unit._sim_soldier_pos[i]
		var vel: Vector2 = unit._sim_body_vel[i]
		var dir: Vector2 = unit._sim_chase_dir[i]
		var pace: float = top * (field.speed_at(pos) if field != null else 1.0)
		var desired: Vector2 = (dir * pace + unit._sim_steer[i]).limit_length(pace)
		if not guard.is_empty() and guard["inside"][i] == 0:
			desired = SoldierBodies.router_terrain_avoid(pos, vel,
					pos + dir * SoldierFlightStep.LOOK_AHEAD, desired, guard["grown"], accel, delta)
		var damped: Vector2 = SoldierCollision.apply_kinetic_friction(vel, mass, 0.0, delta)
		var cap: float = maxf(cap_floor, vel.length())
		var new_vel: Vector2 = ride(damped, desired, accel, Unit.TURN_RATE, delta).limit_length(cap)
		unit._sim_body_vel[i] = new_vel
		if unit.pulling_up(i) and not sheds(damped.length(), desired, accel, delta):
			unit._sim_pulling_up[i] = 0   # the ride holds him at its pace: no flight left to shed
		var shove: Vector2 = contact[i] if not contact.is_empty() else Vector2.ZERO
		unit._sim_soldier_pos[i] = pos + SoldierBodies.with_contact(new_vel, shove, cap) * delta
		if new_vel.length_squared() > SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED:
			unit._sim_soldier_facing[i] = new_vel.normalized()
			unit._render_dirty = true
	SimOps.add(SimOps.BODY_STEP, n)


## A rider's next velocity from `vel`: he swings onto `desired` at `turn` (radians a second) at his
## pace, as a horse at the gallop turns rather than pulling up to, gaining or shedding pace at
## `accel`. At rest, or shoved past the pace he wants, he changes straight toward `desired`.
static func ride(vel: Vector2, desired: Vector2, accel: float, turn: float,
		delta: float) -> Vector2:
	var speed: float = vel.length()
	if speed <= SoldierBodies.REST_SPEED or desired == Vector2.ZERO \
			or sheds(speed, desired, accel, delta):
		return vel.move_toward(desired, accel * delta)
	var swing: float = clampf(vel.angle_to(desired), -turn * delta, turn * delta)
	return (vel / speed).rotated(swing) * move_toward(speed, desired.length(), accel * delta)


## Whether a rider at `speed` is shoved or still running past the pace of `desired` by more than
## he sheds at `accel` in `delta`: ride slows him straight toward it rather than holding its pace.
static func sheds(speed: float, desired: Vector2, accel: float, delta: float) -> bool:
	return speed > desired.length() + accel * delta
