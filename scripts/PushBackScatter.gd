class_name PushBackScatter
extends RefCounted
## SoldierPushBack's write-back: the settled crowd's bodies, speeds and press go back to their units.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Write the resolved crowd back onto `bodies`, the units PushBackUnits.gather read it from, in the
## same order.
static func scatter(bodies: Array[Unit], c: Crowd, delta: float) -> void:
	var k: int = 0
	var visible_sq: float = pow(SoldierBodies.REST_SPEED * delta, 2.0)
	var rest_sq: float = SoldierBodies.REST_SPEED * SoldierBodies.REST_SPEED
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		var routed: bool = u.state == Unit.State.ROUTING
		var has_vel: bool = u._sim_body_vel.size() == n
		u._sim_compression.resize(n)
		u._sim_held_fast.resize(n if c.held_fast.size() == c.pos.size() else 0)
		u._sim_pressed.resize(n if u._sim_dresses_on.size() == n else 0)
		var dressed: bool = not u._sim_pressed.is_empty()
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
			if not u._sim_held_fast.is_empty():
				u._sim_held_fast[i] = c.held_fast[k]
			if dressed:
				u._sim_pressed[i] = c.felt[k]
			k += 1
