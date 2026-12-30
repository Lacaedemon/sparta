class_name SoldierFlightStep
extends RefCounted
## One tick of a routed unit's men. Each runs where SoldierFlight sends him, at his flee pace
## slowed by the ground and the water under him (PathField.speed_at, WaterUnderfoot), and changes his velocity no faster than
## his own acceleration allows: there is no slot, no anchor and no flight of the unit's to keep
## pace with. Near impassable terrain he veers along the face he is running at
## (SoldierBodies.router_terrain_avoid). He faces the way he runs. He looks round only once a
## reaction time (Unit.rout_reaction_ticks), on a battle tick of his own (SoldierFlight.tick), and
## runs the way he then chose until he looks again (Unit._sim_flight_dir, SoldierLookRound); a man
## who finds no way to run stands and fights (SoldierCornered), and one who has fallen lies where he slid
## to until he is up (FallenMan). Called by SoldierBodies.step in
## place of the slot arrival, after the bodies are resized and before the terrain backstop.


## How far along his own line a routed man judges the way round terrain: past any block rect,
## not to a point on it. A solver reach rather than a gameplay quantity, tuned in wu.
const LOOK_AHEAD: float = 10000.0


## Step `unit`'s first `n` routed men by `delta`. `guard` is SoldierBodies._terrain_entry_guard's
## result for this tick (empty: no block terrain).
static func step(unit: Unit, n: int, guard: Dictionary, delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	var body_accel: float = maxf(unit.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var mass: float = unit.combat_profile()["mass"]
	var pitch: float = unit.rank_pitch_wu()
	var field: PathField = PathField.for_unit(unit)
	var wader: Dictionary = WaterUnderfoot.wader(unit)
	var top: float = unit.flee_speed()
	var cap_floor: float = top * unit.superphysical_speed_frac
	var period: int = unit.rout_reaction_ticks()
	var grown: Array[Rect2] = guard["grown"] if not guard.is_empty() else ([] as Array[Rect2])
	_size_choices(unit, n)
	# Every man looks at where his comrades stood and how they ran at the start of the tick
	# (SoldierLookRound, SoldierComrades, SoldierFlightWay.own_side read the unit's arrays), so the
	# new positions and velocities are written once every man has stepped.
	var new_pos := PackedVector2Array()
	new_pos.resize(n)
	var new_vels := PackedVector2Array()
	new_vels.resize(n)
	var comrade_cells: Dictionary = SoldierComradeCells.grid(unit) \
			if unit.rout_follow != SoldierFlight.Follow.ALONE else {}
	var trees: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	for i in range(n):
		var pos: Vector2 = unit._sim_soldier_pos[i]
		var vel: Vector2 = unit._sim_body_vel[i]
		if (SoldierFlight.tick + i) % period == 0:
			SoldierLookRound.look(unit, i, frame, grown)
		var own: Vector2 = unit._sim_flight_dir[i]
		var desired: Vector2 = unit._sim_steer[i]
		if own != Vector2.ZERO:
			var comrades: PackedInt32Array = PackedInt32Array() \
					if SoldierFlightOwn.follow(unit, i) == SoldierFlight.Follow.ALONE \
					else SoldierComrades.ahead(unit, i, own, frame, comrade_cells)
			var dir: Vector2 = SoldierComrades.line(unit, i, own, comrades, pitch)
			desired += dir * top * (field.speed_at(pos) if field != null else 1.0) \
					* WaterUnderfoot.pace_at(wader, pos, dir, top)
		if own != Vector2.ZERO and not guard.is_empty() and guard["inside"][i] == 0:
			desired = SoldierBodies.router_terrain_avoid(pos, vel, pos + own * LOOK_AHEAD,
					desired, guard["grown"], body_accel, delta)
		if trees != null:
			desired = StepRound.way(trees, pos, desired, unit.soldier_body_radius(), unit.obstacle_look)
		var pre: float = vel.length()
		var damped: Vector2 = SoldierCollision.apply_kinetic_friction(vel, mass, 0.0, delta)
		var cap: float = maxf(cap_floor, pre)
		var new_vel: Vector2 = FallenMan.slid(unit, pos, vel, delta) if FallenMan.is_down(unit, i) \
				else damped.move_toward(desired, body_accel * delta).limit_length(cap)
		new_vels[i] = new_vel
		new_pos[i] = pos + new_vel * delta
		if new_vel.length_squared() > SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED:
			face_run(unit, i, new_vel)
			unit._render_dirty = true
	for i in range(n):
		unit._sim_body_vel[i] = new_vels[i]
		unit._sim_soldier_pos[i] = new_pos[i]
	SimOps.add(SimOps.BODY_STEP, n)


## Routed man `i` of `unit`, moving at `vel` (faster than at rest), faces the way he runs; a man
## standing to fight (no flight direction) keeps facing his foe. Body contact calls it too when it
## turns his run (PushBackScatter.scatter).
static func face_run(unit: Unit, i: int, vel: Vector2) -> void:
	if i < unit._sim_flight_dir.size() and unit._sim_flight_dir[i] != Vector2.ZERO:
		unit._sim_soldier_facing[i] = vel.normalized()


## One chosen direction per man; a man with none yet runs for his refuge until he looks round, not
## cornered.
static func _size_choices(unit: Unit, n: int) -> void:
	SoldierFlightOwn.make_up_minds(unit, n)
	RallyLeaders.note_posts(unit)
	unit._sim_is_cornered.resize(n)   # a man added since the last look has not been cornered
	var have: int = unit._sim_flight_dir.size()
	if have == n:
		return
	unit._sim_flight_dir.resize(n)
	for i in range(have, n):
		unit._sim_flight_dir[i] = SoldierFlight.refuge_direction(unit, unit._sim_soldier_pos[i], i)

