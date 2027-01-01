class_name NativeBodies
extends RefCounted
## Hands one unit's men to the C++ copy of SoldierBodies.step's loop over them (native/README.md), and
## takes them back a tick further on. The loop's rare cases are left to the script: men who chase, pull
## up, ride home or follow another man, men on a map with a
## river, and a unit that brakes harder than it speeds up.

static var stepped: int = 0   # units stepped in C++ so far, for a test to see that they were


## Step the first `n` men of `unit` in C++, `given` being what SoldierBodies.step has worked out for
## them. Returns false, with nothing changed, where the library is not in use or a man follows another.
static func step(unit: Unit, n: int, given: Dictionary, march_frac: float,
		straight_march: bool) -> bool:
	var native: RefCounted = NativeSim.bodies()
	if native == null or unit._refresh_explicatio_follow(unit.soldiers) \
			or given["heads"].size() != n or unit._sim_soldier_facing.size() < n:
		return false
	_add_the_men(given, unit)
	_add_the_unit(given, unit)
	_add_the_ground(given, unit)
	_add_the_far(given, unit, n, native, march_frac, straight_march)
	var out: Dictionary = native.step(given)
	if out.is_empty():
		return false
	stepped += 1
	unit._sim_soldier_pos = out["pos"]
	unit._sim_body_vel = out["vel"]
	unit._sim_to_place = out["to_place"]
	if out["moved"]:
		unit._render_dirty = true
	return true


static func _add_the_men(given: Dictionary, unit: Unit) -> void:
	given.merge({"pos": unit._sim_soldier_pos, "vel": unit._sim_body_vel,
			"to_place": unit._sim_to_place, "steer": unit._sim_steer,
			"facing": unit._sim_soldier_facing, "pressed": unit._sim_pressed,
			"going_in": unit._going_in, "guide_pace": _guide_pace.bind(unit)})


## The guide's pace (Unit.guide_speed), with the men as they stand when his turn comes.
static func _guide_pace(pos: PackedVector2Array, vel: PackedVector2Array,
		to_place: PackedVector2Array, unit: Unit) -> float:
	unit._sim_soldier_pos = pos
	unit._sim_body_vel = vel
	unit._sim_to_place = to_place
	return unit.guide_speed()


static func _add_the_unit(given: Dictionary, unit: Unit) -> void:
	var body_radius: float = unit.soldier_body_radius()
	var pitch: float = unit.file_pitch_wu()
	given.merge({"position": unit.position, "max_arrive": unit.jog_speed})
	given["capped"] = unit._reform_holding() or unit.state == Unit.State.IDLE
	given["back_fraction"] = unit.back_speed_fraction
	given["top_speed"] = unit.move_speed * unit.superphysical_speed_frac
	given["share_from"] = pitch * unit.march_share_from_pitches
	given["share_full"] = pitch * unit.march_share_full_pitches
	given["follow_dist"] = body_radius * 2.0 * SoldierBodies.LANE_FOLLOWER_DIST_MULT
	given["follow_side"] = body_radius * SoldierBodies.LANE_FOLLOWER_LATERAL_MULT
	given.merge({"arrive_eps": SoldierBodies.ARRIVE_EPS, "min_dist": SoldierBodies.MIN_DIST,
			"rest_speed": SoldierBodies.REST_SPEED})
	given["friction"] = SoldierCombat.KINETIC_FRICTION_DAMPING
	given["friction_boost"] = SoldierCombat.KINETIC_FRICTION_STATIONARY_BOOST
	given["friction_reference"] = SoldierCombat.KINETIC_FRICTION_VELOCITY_REFERENCE


static func _add_the_ground(given: Dictionary, unit: Unit) -> void:
	var standing: StandingBodies = given["standing"]
	var r: float = unit.soldier_body_radius()
	given["hard"] = OwnGround.pace(unit, 1.0)
	given["body_radius"] = r
	given["look"] = unit.obstacle_look
	given["walk_speed"] = unit.walk_speed
	given["way_round"] = StepRound.way
	given["trunks"] = standing.ground_within(unit.obstacle_look + r + standing.widest()) \
			if standing != null else [] as Array[Rect2]


## The men too far from their slots to walk straight there, and each one's way (SoldierBodies.arrival_target,
## which turns by the engine's own sines). A man's way hangs on nobody else's step, so all are read first.
static func _add_the_far(given: Dictionary, unit: Unit, n: int, native: RefCounted,
		march_frac: float, straight_march: bool) -> void:
	var far := PackedInt32Array()
	var ways := PackedVector2Array()
	if not given["turning"] and not given["straight_in"]:
		var slots: PackedVector2Array = given["slots"]
		var engaged: PackedByteArray = given["engaged"]
		var mult: float = SoldierBodies.MARCHING_CORRIDOR_PROXIMITY_MULT if march_frac >= 1.0 \
				else SoldierBodies.CORRIDOR_PROXIMITY_MULT
		var near: float = unit.file_pitch_wu() * mult
		for i: int in native.far_from_slot(unit._sim_soldier_pos, slots, unit._sim_soldier_broken, n,
				near * near):
			if given["keeps"] and engaged[i] == 0:
				continue   # he goes by the men he keeps on
			far.append(i)
			ways.append(SoldierBodies.arrival_target(unit, i, slots[i], n, march_frac, straight_march))
	given["far"] = far
	given["far_ways"] = ways
