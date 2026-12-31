class_name PushBackGroups
extends RefCounted
## The units of a push-back crowd (PushBackCrowd): which unit each man belongs to, and the contact
## rules each unit's men share.

## Per man: which unit he belongs to, an index into the group arrays below.
var group := PackedInt32Array()
## Per group: the distance two of its men touch at.
var group_touch := PackedFloat32Array()
## Per group: the block rects grown by its men's radius (Array[Rect2]); empty for no rock.
var group_grown: Array = []
## Per group: the faces of the union of those rects (RockFaces.of), worked out here as the crowd
## is gathered; empty for no rock.
var group_faces: Array[PackedFloat32Array] = []
## Per group: the corners of the box round all of those rects; inside out for no rock.
var group_rock_low := PackedVector2Array()
var group_rock_high := PackedVector2Array()
## Per group: the ground its men may be pushed about on (UnitTargeting.ground_of); a rect with
## no area for none.
var group_ground: Array[Rect2] = []
## Per group: how fast (wu/s^2) its men's own steps shed speed they are not driving at
## (SoldierBodies.body_brake_accel_for); INF for not given.
var group_shed := PackedFloat32Array()
## Per group: the fastest (wu/s) a man's own step takes him at (Unit.move_speed times
## superphysical_speed_frac, the ceiling SoldierBodies.step lays on it); INF for not given.
var group_legs := PackedFloat32Array()
## The pairs of groups whose men pass through each other (a relief pair: PushBackOrder._free_relief),
## keyed by Vector2i(lower group, higher group). Empty for none.
var group_free := {}

## Add a unit's worth of contact rules; returns its group index. `ground` is the ground its men
## may be pushed about on; a rect with no area leaves them unbounded. `shed`, how fast its men's
## steps shed speed (group_shed); `legs`, how fast they take them at most (group_legs).
func add_group(touch: float, grown: Array[Rect2], ground: Rect2 = Rect2(),
		shed: float = INF, legs: float = INF) -> int:
	group_touch.append(touch)
	group_grown.append(grown)
	group_faces.append(RockFaces.of(grown))
	var low := Vector2.INF
	var high := -Vector2.INF
	for r in grown:
		low = low.min(r.position)
		high = high.max(r.end)
	group_rock_low.append(low)
	group_rock_high.append(high)
	group_ground.append(ground)
	group_shed.append(shed)
	group_legs.append(legs)
	return group_touch.size() - 1

## Whether men `i` and `j` pass through each other: their groups are a pair in group_free.
## native/src/ copies this in C++ (native/README.md): change both together.
func passes(i: int, j: int) -> bool:
	return not group_free.is_empty() and group[i] != group[j] \
			and group_free.has(Vector2i(mini(group[i], group[j]), maxi(group[i], group[j])))
