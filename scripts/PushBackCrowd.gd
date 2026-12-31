class_name PushBackCrowd
extends PushBackPressed
## The men of every close-tier unit, as flat arrays: what resolve() works on, and what a test
## builds by hand. Shared rules: PushBackGroups; output: PushBackOut; who is held where and who pressed whom: PushBackPressed.
## Where each man stood when the tick began.
var start := PackedVector2Array()
## Where his own step took him: resolved in place.
var pos := PackedVector2Array()
## His own step this tick, before contact (pos - start as gathered; after stopping short, the
## step he took).
var step := PackedVector2Array()
## How far the rock and the trunks held him back off his own step before he was gathered
## (Unit._held_off): what of his step went into them, which `step` no longer holds. Zero for a man
## built by hand, whose step the push-back holds off itself.
var held_off := PackedVector2Array()
## His velocity as his own step left it: contact changes it (resolved in place).
var vel := PackedVector2Array()
## His velocity as his own step left it, kept as gathered: the speed no hold takes off him
## (PushBackHold._fence).
var own := PackedVector2Array()
## His velocity as the tick began (Unit._vel_at_step): how his comrades saw him going on the last
## tick, not the step he takes this tick, which nobody but he knows yet. A crowd built by hand
## takes his velocity as his own step left it.
var seen := PackedVector2Array()
var mass := PackedFloat32Array()
var radius := PackedFloat32Array()
## The most force (mass * wu/s^2) his legs push back with.
var strength := PackedFloat32Array()
var team := PackedInt32Array()
## 1 when he stops short of his comrades.
var stops := PackedByteArray()
## 1 when the rock holds him (he did not begin the tick inside the drawn rock).
var holds := PackedByteArray()
## 1 when he lies felled.
var down := PackedByteArray()
## 1 for a man running from the enemy (PushBackRuns.runs): struck by an enemy he is hurt and may be
## felled (PushBackStruck).
var runs := PackedByteArray()
## His bracing (Unit.soldier_brace), against being felled.
var brace := PackedFloat32Array()
## The grip the water leaves him (WaterUnderfoot.grip_at). Empty on a map with no river.
var grip := PackedFloat32Array()
## The change in speed this tick's hard blows have made him so far, summed: he is hurt once by the
## sum when the blows are done (PushBackStruck._hurt).
var blown := PackedVector2Array()
## The pace (wu/s) he steps out of a body he began the tick inside: his walking speed.
var pace := PackedFloat32Array()
## His way (wu) from where he stood to his own place when he stepped (Unit._sim_to_place):
## zero for a man with no place to go to.
var place := PackedVector2Array()
## The most speed (wu/s^2) he can shed pulling up (Unit.pull_up_accel): INF for a
## man who can always pull up short.
var brake := PackedFloat32Array()
## The file of his own place in his unit's order (PushBackOrder._files): -1 for a man whose
## unit deals no files, or who has no place to go to (a routed man, PushBackUnits.gather).
var file := PackedInt32Array()
## Per man: his file leader, the man of his file one rank ahead of him in his unit's order
## (PushBackOrder._set_leaders), whom he follows when in doubt (PushBackFollow); -1 for none (the
## head of a file, or a man whose unit deals no files).
var leader := PackedInt32Array()
## Per man: the comrade he dresses on (Unit._sim_dresses_on, PushBackDress); -1 for nobody.
var dresses := PackedInt32Array()
## Per man: the comrades he felt held fast against him on the last tick (Unit._sim_held_against,
## SoldierPressStop._note_held), by their index in the crowd: his own memory of who did not give
## way to his touch, from before this tick's step (PushBackLean).
var held_last: Array[PackedInt32Array] = []
## Per man, per comrade of held_last: the unit way he felt that comrade held (Unit._sim_held_ways).
var held_last_way: Array[PackedVector2Array] = []
## Per man: where contact may move him (_lay_fence), his ground grown to take in where he began
## the tick and where his own moves left him, so contact never carries him further off it than
## he went himself. No area for no bound.
var fence: Array[Rect2] = []
var bounds := Rect2()
## The largest of `radius`.
var max_radius: float = 0.0

## Add one man; returns his index.
func add(p_start: Vector2, p_pos: Vector2, p_vel: Vector2, p_mass: float, p_radius: float,
		p_strength: float, p_team: int, p_group: int, p_stops: bool, p_holds: bool,
		p_down: bool = false, p_pace: float = INF, p_place: Vector2 = Vector2.ZERO,
		p_brake: float = INF, p_file: int = -1, p_runs: bool = false, p_brace: float = 0.0,
		p_in_press: bool = false) -> int:
	in_press.append(1 if p_in_press else 0)
	file.append(p_file)
	leader.append(-1)
	dresses.append(-1)
	held_last.append(PackedInt32Array())
	held_last_way.append(PackedVector2Array())
	felt.append(Vector2.ZERO)
	pace.append(p_pace)
	brake.append(p_brake)
	place.append(p_place)
	start.append(p_start)
	pos.append(p_pos)
	step.append(p_pos - p_start)
	held_off.append(Vector2.ZERO)
	vel.append(p_vel)
	own.append(p_vel)
	seen.append(p_vel)
	mass.append(p_mass)
	radius.append(p_radius)
	max_radius = maxf(max_radius, p_radius)
	strength.append(0.0 if p_down else p_strength)
	team.append(p_team)
	group.append(p_group)
	stops.append(1 if p_stops else 0)
	holds.append(1 if p_holds else 0)
	runs.append(1 if p_runs else 0)
	brace.append(p_brace)
	blown.append(Vector2.ZERO)
	hurt.append(0.0)
	fell.append(0)
	struck_by.append(-1)
	down.append(1 if p_down else 0)
	compression.append(0.0)
	rock_n.append(Vector2.ZERO)
	fence_n.append(Vector2.ZERO)
	trunk_by.append(PackedVector3Array())
	return pos.size() - 1
