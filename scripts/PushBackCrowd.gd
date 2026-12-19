class_name PushBackCrowd
extends RefCounted
## The men of every close-tier unit, as flat arrays: what resolve() works on, and what a test
## builds by hand.
## Where each man stood when the tick began.
var start := PackedVector2Array()
## Where his own step took him: resolved in place.
var pos := PackedVector2Array()
## His own step this tick, before contact (pos - start as gathered; after stopping short, the
## step he took).
var step := PackedVector2Array()
## His velocity as his own step left it: contact changes it (resolved in place).
var vel := PackedVector2Array()
## His velocity as his own step left it, kept as gathered: the speed no hold takes off him
## (PushBackHold._fence).
var own := PackedVector2Array()
var mass := PackedFloat32Array()
var radius := PackedFloat32Array()
## The most force (mass * wu/s^2) his legs push back with.
var strength := PackedFloat32Array()
var team := PackedInt32Array()
## Which unit he belongs to: an index into group_touch and group_grown.
var group := PackedInt32Array()
## 1 when he stops short of his comrades.
var stops := PackedByteArray()
## 1 when the rock holds him (he did not begin the tick inside the drawn rock).
var holds := PackedByteArray()
## 1 when he lies felled.
var down := PackedByteArray()
## 1 for a man running from the enemy (PushBackUnits._runs): struck by an enemy he is hurt and may be
## felled (PushBackStruck).
var runs := PackedByteArray()
## His bracing (Unit.soldier_brace), against being felled.
var brace := PackedFloat32Array()
## Out: health he lost to blows this tick, whether a blow felled him, and the group of the last
## enemy to strike him (-1 for none).
var hurt := PackedFloat32Array()
var fell := PackedByteArray()
var struck_by := PackedInt32Array()
## The pace (wu/s) he steps out of a body he began the tick inside: his walking speed.
var pace := PackedFloat32Array()
## His way (wu) from where he stood to his own place when he stepped (Unit._sim_to_place):
## zero for a man with no place to go to.
var place := PackedVector2Array()
## The most speed (wu/s^2) he can shed pulling up (Unit.pull_up_accel): INF for a
## man who can always pull up short.
var brake := PackedFloat32Array()
## The file of his own place in his unit's order (Unit._sim_soldier_file): -1 for a man whose
## unit deals no files.
var file := PackedInt32Array()
## Per man: his file leader, the man of his file one rank ahead of him in his unit's order
## (PushBackOrder._set_leaders), whom he follows when in doubt (PushBackFollow); -1 for none (the
## head of a file, or a man whose unit deals no files).
var leader := PackedInt32Array()
## Per group: the distance two of its men touch at.
var group_touch := PackedFloat32Array()
## Per group: the block rects grown by its men's radius (Array[Rect2]); empty for no rock.
var group_grown: Array = []
## Per group: the ground its men may be pushed about on (UnitTargeting.ground_of); a rect with
## no area for none.
var group_ground: Array[Rect2] = []
## Per group: how fast (wu/s^2) its men's own steps shed speed they are not driving at
## (SoldierBodies.body_brake_accel_for); INF for not given.
var group_shed := PackedFloat32Array()
## The pairs of groups whose men pass through each other (a relief pair: PushBackOrder._free_relief),
## keyed by Vector2i(lower group, higher group). Empty for none.
var group_free := {}
## Per man: where contact may move him (_lay_fence), his ground grown to take in where he began
## the tick and where his own moves left him, so contact never carries him further off it than
## he went himself. No area for no bound.
var fence: Array[Rect2] = []
var bounds := Rect2()
## The largest of `radius`.
var max_radius: float = 0.0
## Out: the force pressed on each man this tick.
var compression := PackedFloat32Array()

## Add one man; returns his index.
func add(p_start: Vector2, p_pos: Vector2, p_vel: Vector2, p_mass: float, p_radius: float,
		p_strength: float, p_team: int, p_group: int, p_stops: bool, p_holds: bool,
		p_down: bool = false, p_pace: float = INF, p_place: Vector2 = Vector2.ZERO,
		p_brake: float = INF, p_file: int = -1, p_runs: bool = false, p_brace: float = 0.0) -> int:
	file.append(p_file)
	leader.append(-1)
	pace.append(p_pace)
	brake.append(p_brake)
	place.append(p_place)
	start.append(p_start)
	pos.append(p_pos)
	step.append(p_pos - p_start)
	vel.append(p_vel)
	own.append(p_vel)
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
	hurt.append(0.0)
	fell.append(0)
	struck_by.append(-1)
	down.append(1 if p_down else 0)
	compression.append(0.0)
	return pos.size() - 1

## Add a unit's worth of contact rules; returns its group index. `ground` is the ground its men
## may be pushed about on; a rect with no area leaves them unbounded. `shed`, how fast its men's
## steps shed speed (group_shed).
func add_group(touch: float, grown: Array[Rect2], ground: Rect2 = Rect2(),
		shed: float = INF) -> int:
	group_touch.append(touch)
	group_grown.append(grown)
	group_ground.append(ground)
	group_shed.append(shed)
	return group_touch.size() - 1

## Whether men `i` and `j` pass through each other: their groups are a pair in group_free.
func passes(i: int, j: int) -> bool:
	return not group_free.is_empty() and group[i] != group[j] \
			and group_free.has(Vector2i(mini(group[i], group[j]), maxi(group[i], group[j])))
