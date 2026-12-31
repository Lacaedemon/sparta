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
	var wheelers: Dictionary[Unit, PackedVector2Array] = ClearToWheel.bound(units)
	var crowd := gather(bodies)
	PushBackSettle.settle(crowd, delta)
	PushBackScatter.scatter(bodies, crowd, delta)
	PushBackFelt._scatter(bodies, crowd)
	PushBackStruck._land(bodies, crowd)   # reaps only runners, and no runner wheels
	# What each wheel lost to the bodies that stopped its men, man by man, before crush lays any out.
	ClearToWheel.lost(wheelers)
	# Last, as it lays out the men it kills and so closes up every unit's arrays.
	SoldierCrush.harm_all(bodies, delta)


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
	for u in bodies:
		var field: PathField = PathField.for_unit(u)
		var rock: bool = field != null and field.has_block_terrain()
		var drawn: Array[Rect2] = field.block_rects() if rock else ([] as Array[Rect2])
		if rock:
			c.bounds = field.field_bounds()
		var wader: Dictionary = WaterUnderfoot.wader(u)
		var n: int = u._sim_soldier_pos.size()
		var r: float = u.soldier_body_radius()
		var grown: Array[Rect2] = field.grown_block_rects(r) if rock else ([] as Array[Rect2])
		var g: int = c.add_group(same_unit_touch(u), grown, UnitTargeting.ground_of(u),
				SoldierBodies.body_brake_accel_for(u), u.move_speed * u.superphysical_speed_frac)
		var mass: float = u.combat_profile()["mass"]
		var strength: float = strength_of(u, mass)
		var brake: float = u.pull_up_accel
		# A running man presses on into his comrades, and so does a rider riding at a runner he sees
		# (SoldierPursuitStep.chasing): he gallops at a man, not at a place in the ranks. Every other
		# man stops short of them, a fighting man included. Each man answers for himself: a man of a
		# routed regiment who stands stops short too (PushBackRuns).
		var flight: PackedVector2Array = u._sim_flight_dir
		var rides: bool = not u._sim_chase_dir.is_empty()   # only then may a rider be chasing
		var started: int = u._pos_at_step.size()
		var went: int = u._vel_at_step.size()
		var files: PackedInt32Array = PushBackOrder._files(u, n)
		# A man with no way to a place (a routed man, Unit._sim_to_place) has no place in a file either.
		var placed: bool = u._sim_to_place.size() == n
		var brace: float = u.soldier_brace()
		var first: int = c.pos.size()   # this unit's first man in the crowd
		for i in range(n):
			var p: Vector2 = u._sim_soldier_pos[i]
			var p0: Vector2 = u._pos_at_step[i] if i < started else p   # a man added this tick
			var v: Vector2 = u._sim_body_vel[i] if i < u._sim_body_vel.size() else Vector2.ZERO
			var down: bool = i < u._sim_prone.size() and u._sim_prone[i] > 0.0
			var holds: bool = rock and not PathField.inside_any_rect(p0, drawn)
			var place: Vector2 = u._sim_to_place[i] if placed else Vector2.ZERO
			var runs: bool = i < flight.size() and PushBackRuns.runs(v, flight[i])
			var stops: bool = not runs and not (rides and SoldierPursuitStep.chasing(u, i))
			var k: int = c.add(p0, p, v, mass, r, strength, u.team, g, stops, holds, down,
					u.walk_speed, place, brake, files[i] if placed else -1, runs, brace,
					i < u._sim_held_fast.size() and u._sim_held_fast[i] == 1)
			if not wader.is_empty():
				c.grip.append(WaterUnderfoot.grip_at(wader, p))
			if i < went:   # a man added this tick was seen going as his own step left him
				c.seen[k] = u._vel_at_step[i]
			if i < u._held_off.size():
				c.held_off[k] = u._held_off[i]
			# Whom he felt held fast last tick, and which way (PushBackLean).
			if u._sim_held_against.size() == n and u._sim_held_ways.size() == n:
				var held := PackedInt32Array()
				for j in (u._sim_held_against[i] as PackedInt32Array):
					held.append(first + j)
				c.held_last[k] = held
				c.held_last_way[k] = u._sim_held_ways[i]
		PushBackOrder._set_leaders(c, u, n, first)
		PushBackDress._set_dressing(c, u, n, first)
	PushBackOrder._free_relief(c, bodies)
	return c
