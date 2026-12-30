class_name SoldierPursuitStep
extends RefCounted
## Horse riding a router down, rider by rider. A rider under an order to pursue (SoldierTakeUp)
## rides at the nearest routed man he sees, looking round once a reaction time
## (Unit.rout_reaction_ticks) on a battle tick of his own (SoldierFlight.tick), while he sees one
## (Unit._sim_chase_dir not ZERO), and strikes the routed men in his reach (SoldierPursuitStrike). A
## rider who sees none keeps to his order, on his place in the ranks (SoldierBodies.step). At Cannae
## the Numidian horse cut most of the fleeing Roman cavalry down (Polybius 3.116); riding at the
## nearest is the sim's choice. Foot follow a rout in their ranks (SoldierFootPursuit).


## What Unit._sim_riding_back holds for a man on his way back to his place, and for the man a rallied
## unit re-forms on (Unit._reform_on), whom the others come back to.
const BACK: int = 1
const LEADS: int = 2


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
	return i < unit._sim_riding_back.size() and unit._sim_riding_back[i] == BACK


## Whether man `i` of `unit` is the one the others are on their way back to (LEADS).
static func leads(unit: Unit, i: int) -> bool:
	return i < unit._sim_riding_back.size() and unit._sim_riding_back[i] == LEADS


## Whether any rider of `unit` is away on a chase: riding a runner down, or riding back from one.
static func any_away(unit: Unit) -> bool:
	return is_pursuing(unit) or unit._sim_riding_back.has(BACK)


## Whether a man of `unit` who is not away on a chase has a man of the routed `other` within his own
## weapon's reach (Unit.soldier_reach): what the runner could reach, a broken archer's bow above all,
## does not count. True for a pair with no men to read (Unit._no_men_between).
static func ranks_reach(unit: Unit, other: Unit) -> bool:
	if unit._no_men_between(other):
		return true
	var reach_sq: float = unit.soldier_reach() * unit.soldier_reach()
	for i in unit._sim_soldier_pos.size():
		if chasing(unit, i) or riding_back(unit, i):
			continue
		for runner in other._sim_soldier_pos:
			if unit._sim_soldier_pos[i].distance_squared_to(runner) <= reach_sq:
				return true
	return false


## Whether rider `i` of `unit` stands in his place: his place in `slots` lies under his own horse,
## within his body's radius (Unit.soldier_body_radius) of him, the contact distance of the body sim.
static func on_his_place(unit: Unit, i: int, slots: PackedVector2Array) -> bool:
	var reach: float = unit.soldier_body_radius()
	return unit._sim_soldier_pos[i].distance_squared_to(slots[i]) <= reach * reach


## Each of `unit`'s first `n` riders riding back from a chase who now stands in his place (on
## `slots`) is back: he no longer rides back. A rallied unit's man who runs across his place as he pulls
## up from his flight is not back yet. Returns whether any rider is still away (any_away).
static func come_back(unit: Unit, n: int, slots: PackedVector2Array) -> bool:
	if unit._sim_riding_back.is_empty():
		return is_pursuing(unit)
	if unit._sim_riding_back.size() != n:
		unit._sim_riding_back.resize(n)   # a rider added since the chase began rode in no chase
	var back: int = 0
	var rallying: bool = unit._sim_riding_back.has(LEADS)
	for i in range(n):
		if riding_back(unit, i) and not chasing(unit, i) and WayHome.is_home(unit, i, slots[i]) \
				and not (rallying and _runs_across(unit, i)):
			unit._sim_riding_back[i] = 0
		back += int(riding_back(unit, i))
	if back == 0:
		unit._sim_riding_back = PackedByteArray()
		unit._sim_rounds = PackedVector2Array()
	return any_away(unit)


## Whether man `i` of `unit` still moves faster than a walk over the unit's own march.
static func _runs_across(unit: Unit, i: int) -> bool:
	return (unit._sim_body_vel[i] - unit._approach_velocity).length() > unit.walk_speed


## Step those of `unit`'s first `n` riders who are riding a routed man down by `delta`; `guard`
## as SoldierFlightStep.step's. The others are stepped on their places (SoldierBodies.step).
static func step(unit: Unit, n: int, guard: Dictionary, delta: float) -> void:
	var accel: float = maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var mass: float = unit.combat_profile()["mass"]
	var top: float = unit.move_speed
	var cap_floor: float = top * unit.superphysical_speed_frac
	var field: PathField = PathField.for_unit(unit)
	var wader: Dictionary = WaterUnderfoot.wader(unit)
	var contact: PackedVector2Array = SoldierBodies.standoff_free(unit, n, cap_floor)
	var trees: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	for i in range(n):
		if not chasing(unit, i):
			continue
		var pos: Vector2 = unit._sim_soldier_pos[i]
		var vel: Vector2 = unit._sim_body_vel[i]
		var dir: Vector2 = unit._sim_chase_dir[i]
		var pace: float = top * (field.speed_at(pos) if field != null else 1.0) \
				* WaterUnderfoot.pace_at(wader, pos, dir, top)
		var desired: Vector2 = (dir * pace + unit._sim_steer[i]).limit_length(pace)
		if not guard.is_empty() and guard["inside"][i] == 0:
			desired = SoldierBodies.router_terrain_avoid(pos, vel,
					pos + dir * SoldierFlightStep.LOOK_AHEAD, desired, guard["grown"], accel, delta)
		if trees != null:
			desired = StepRound.way(trees, pos, desired, unit.soldier_body_radius(), unit.obstacle_look)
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
