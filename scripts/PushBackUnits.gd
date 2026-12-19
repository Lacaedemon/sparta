class_name PushBackUnits
extends RefCounted
## SoldierPushBack's units: gather their men into a crowd, settle it, write it back.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Resolve body contact for every close-tier unit of `units` after their bodies stepped this tick.
static func resolve(units: Array, delta: float) -> void:
	if delta <= 0.0:
		return
	var bodies: Array[Unit] = []
	for o in units:
		var u := o as Unit
		if u != null and u.tier != FormationTier.FAR and not u._sim_soldier_pos.is_empty():
			bodies.append(u)
	if bodies.is_empty():
		return
	bodies.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	var crowd := gather(bodies)
	PushBackSettle.settle(crowd, delta)
	scatter(bodies, crowd, delta)
	PushBackStruck._land(bodies, crowd)


## The distance under which two men of `unit` touch: two bodies' width, or the tightest pitch the
## order packs its men to when that is nearer, since close orders (a shield wall, a testudo) pack
## men closer than two bodies.
static func same_unit_touch(unit: Unit) -> float:
	var two: float = unit.soldier_body_radius() * 2.0
	var file_pitch: float = unit.file_pitch_wu()
	var rank_pitch: float = unit.rank_pitch_wu()
	var tight: float = minf(file_pitch, rank_pitch) if rank_pitch > 0.0 else file_pitch
	return minf(two, tight) if tight > 0.0 else two


## The force a man of `unit` pushes back with: his mass, times push_back_accel_mult, times the
## acceleration his legs drive him with.
static func strength_of(unit: Unit, mass: float) -> float:
	return mass * maxf(0.0, unit.push_back_accel_mult) * SoldierBodies.body_brake_accel_for(unit)


## Build the crowd from `bodies` (close-tier units in uid order) after their step.
static func gather(bodies: Array[Unit]) -> Crowd:
	var c := Crowd.new()
	var field: PathField = PathField.active
	var rock: bool = field != null and field.has_block_terrain()
	var drawn: Array[Rect2] = field.block_rects() if rock else ([] as Array[Rect2])
	if rock:
		c.bounds = field.field_bounds()
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		var r: float = u.soldier_body_radius()
		var grown: Array[Rect2] = field.grown_block_rects(r) if rock else ([] as Array[Rect2])
		var g: int = c.add_group(same_unit_touch(u), grown, UnitTargeting.ground_of(u),
				SoldierBodies.body_brake_accel_for(u))
		var mass: float = u.combat_profile()["mass"]
		var strength: float = strength_of(u, mass)
		var brake: float = u.pull_up_accel
		# A running man presses on into his comrades, and so does a man with a foe in reach of him
		# (ManContact's mark this tick), and a rider riding at a runner he sees
		# (SoldierPursuitStep.chasing): ManContact files no man who only runs, so the rider closing
		# on one is marked by no foe, yet he gallops at a man, not at a place in the ranks. Every
		# other man stops short of them. Each man answers for himself: a man of a fighting regiment
		# with no foe near him still stops short, and so does a man of a routed one who stands
		# (_runs).
		var flight: PackedVector2Array = u._sim_flight_dir
		var marks: bool = u.reads_men_this_frame() and u._sim_in_reach.size() == n
		var rides: bool = not u._sim_chase_dir.is_empty()   # only then may a rider be chasing
		var started: int = u._pos_at_step.size()
		var dealt: bool = u._sim_soldier_file.size() == n
		var brace: float = u.soldier_brace()
		var first: int = c.pos.size()   # this unit's first man in the crowd
		for i in range(n):
			var p: Vector2 = u._sim_soldier_pos[i]
			var p0: Vector2 = u._pos_at_step[i] if i < started else p   # a man added this tick
			var v: Vector2 = u._sim_body_vel[i] if i < u._sim_body_vel.size() else Vector2.ZERO
			var down: bool = i < u._sim_prone.size() and u._sim_prone[i] > 0.0
			var holds: bool = rock and not PathField.inside_any_rect(p0, drawn)
			var place: Vector2 = u._sim_to_place[i] if u._sim_to_place.size() == n else Vector2.ZERO
			var runs: bool = i < flight.size() and _runs(v, flight[i])
			var stops: bool = not runs and not (marks and u._sim_in_reach[i] != 0) \
					and not (rides and SoldierPursuitStep.chasing(u, i))
			c.add(p0, p, v, mass, r, strength, u.team, g, stops, holds, down, u.walk_speed, place,
					brake, u._sim_soldier_file[i] if dealt else -1, runs, brace)
		_set_leaders(c, u, n, first)
	# A relief pair (a live friendly_target link) passes through, as Unit._separation_exempt lets
	# it in SoldierSteering; its mover-and-idle case is left out, as those men's bodies meet.
	for a in range(bodies.size()):   # group g is bodies[g]: each unit added one group, in order
		for b in range(a + 1, bodies.size()):
			if bodies[a]._friendly_target_paired_with(bodies[b]):
				c.group_free[Vector2i(a, b)] = true
	return c


## Whether a man runs from the enemy (Crowd.runs), by what he himself does this tick: he has a way of
## flight of his own (`way`, Unit._sim_flight_dir: the way he chose from the threat he saw when he
## last looked round, SoldierLookRound; ZERO for a man who stands to fight, or who is not fleeing),
## and his own step, as it left him before contact (`vel`), moves him. It need not move him along
## that way: a runner going round a foe or a comrade on his way still runs. A man barely moving is
## standing, by the rule ManContact uses to tell a moving body from one at rest
## (SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, SoldierEnemyContact).
static func _runs(vel: Vector2, way: Vector2) -> bool:
	return way != Vector2.ZERO \
			and vel.length_squared() > pow(SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, 2.0)


## Each man of `u` (`n` men, the first at crowd index `first`) knows his file leader (Crowd.leader):
## the man of his file one rank ahead of him, as each man of a file knows the man he stands behind.
## In the line his file and rank are dealt (Unit._sim_soldier_file, _sim_soldier_rank); in the square
## they are those of his cell in its rank-major grid (Unit._sim_soldier_square_slot,
## UnitFormation.square_files). A unit that deals neither leaves every leader -1.
static func _set_leaders(c: Crowd, u: Unit, n: int, first: int) -> void:
	var fr: Array[Vector2i] = []   # each man's (file, rank) in his unit's order
	if u.in_square() and u._sim_soldier_square_slot.size() == n:
		var files: int = UnitFormation.square_files(n)
		for i in range(n):
			var cell: int = u._sim_soldier_square_slot[i]
			fr.append(Vector2i(cell % files, cell / files))
	elif u._sim_soldier_file.size() == n and u._sim_soldier_rank.size() == n:
		for i in range(n):
			fr.append(Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i]))
	else:
		return
	var at := {}   # Vector2i(file, rank) -> the man of that file and rank
	for i in range(n):
		at[fr[i]] = i
	for i in range(n):
		var ahead: int = at.get(fr[i] - Vector2i(0, 1), -1)
		if ahead >= 0:
			c.leader[first + i] = first + ahead


## Write the resolved crowd back onto `bodies`, the units gather() read it from, in the same order.
static func scatter(bodies: Array[Unit], c: Crowd, delta: float) -> void:
	var k: int = 0
	var visible_sq: float = pow(SoldierBodies.REST_SPEED * delta, 2.0)
	var rest_sq: float = SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		var routed: bool = u.state == Unit.State.ROUTING
		var has_vel: bool = u._sim_body_vel.size() == n
		u._sim_compression.resize(n)
		for i in range(n):
			if c.pos[k].distance_squared_to(u._sim_soldier_pos[i]) > visible_sq:
				u._render_dirty = true
			u._sim_soldier_pos[i] = c.pos[k]
			if has_vel:
				if routed and c.vel[k] != u._sim_body_vel[i] \
						and c.vel[k].length_squared() > rest_sq:
					SoldierFlightStep.face_run(u, i, c.vel[k])
				u._sim_body_vel[i] = c.vel[k]
			u._sim_compression[i] = c.compression[k]
			k += 1
