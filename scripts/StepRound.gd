class_name StepRound
extends RefCounted
## A man walks round the trunk or boulder in his way (StandingBodies). He sees it a few paces off and
## bears off just enough to clear it, on the side his own way already passes it, so each man of a
## file goes round by himself and is back on his way beyond it: the files part and close again on
## their own. Dio has Varus's men, packed together in the forest, run into each other and into the
## trees (56.21); so a man with no room beside him is held by the trunk and waits.
## Sim's own modelling: no source tells how a file goes round a tree.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## How far off he sees and bears round it, by default (Unit.obstacle_look): two or three paces.
const LOOK: float = 2.0 * WorldScaleRef.WU_PER_M


## The velocity a man of body radius `r` at `pos` steps at when he would go at `want` and `place` is
## the way to his own place: turned to pass clear of the nearest body of `bodies` that stands in his
## way within `look`. `halts` says his place moves no further: a place too near a trunk to stand on
## he does not circle, but stops beside the trunk. A man who already overlaps one steps out of it.
static func way(bodies: StandingBodies, pos: Vector2, want: Vector2, r: float, look: float,
		place: Vector2 = Vector2.ZERO, halts: bool = false, out_pace: float = 0.0) -> Vector2:
	var pace: float = want.length()
	var ahead: Vector2 = want / pace if pace > SoldierBodies.MIN_DIST else Vector2.ZERO
	var nearest: float = INF
	var turned: Vector2 = want
	for body in bodies.near(pos, look + r + bodies.widest()):
		var to: Vector2 = Vector2(body.x, body.y) - pos
		var clear: float = r + body.z
		var off: float = to.length()
		if off >= nearest:
			continue
		if off < clear - SoldierBodies.ARRIVE_EPS:
			nearest = off
			var out: Vector2 = -to / off if off > 0.0 else Vector2.RIGHT
			turned = want + out * maxf(0.0, out_pace - want.dot(out))
			continue
		# Not in his way: behind him, or passed clear of.
		if to.dot(ahead) <= 0.0 or absf(ahead.cross(to)) >= clear or (halts and place.distance_to(to) < clear):
			continue
		nearest = off
		# Bear off onto the line that just touches the circle he must keep out of.
		var side: float = -1.0 if ahead.cross(to) >= 0.0 else 1.0
		turned = (to / off).rotated(side * asin(minf(1.0, clear / off))) * pace
	return turned


## Hold every man of `unit`, who began the tick at `from`, off the trunks and boulders, and drop the
## speed that carries him into one.
static func hold(bodies: StandingBodies, unit: Unit, from: PackedVector2Array) -> void:
	var r: float = unit.soldier_body_radius()
	# A man with no body in reach stays where he is, so where C++ finds the others, only they are read.
	var native: RefCounted = NativeSim.bodies()
	var near: Variant = range(from.size()) if native == null else native.within(
			unit._sim_soldier_pos, bodies.ground_within(r + bodies.widest()), from.size())
	for i: int in near:
		var p: Vector2 = unit._sim_soldier_pos[i]
		var q: Vector2 = bodies.held_off(from[i], p, r)
		if q == p:
			continue
		unit._sim_soldier_pos[i] = q
		var out: Vector2 = (q - p).normalized()
		unit._sim_body_vel[i] -= out * minf(0.0, unit._sim_body_vel[i].dot(out))
