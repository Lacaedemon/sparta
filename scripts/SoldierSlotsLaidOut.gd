class_name SoldierSlotsLaidOut
extends RefCounted
## Where each slot of a unit's own grid lies in the field.


## `slots` turned by `angle` about the unit and moved to where it stands, `at`. `mirrored` is a
## countermarch reform: negate the local file (x) coordinate before rotating, instead of just
## rotating the raw slot. A plain rotation is a point reflection of the pre-reform grid (it swaps
## a soldier to the opposite flank: see Unit._formation_mirror_x); negating x first turns that into
## a depth-only reflection, so a body keeps its own flank and only trades its rank (front <-> rear),
## a real countermarch, not a mirror-image swap.
## native/src/ copies this in C++ (native/README.md): change both together.
static func laid_out(slots: PackedVector2Array, mirrored: bool, angle: float, at: Vector2
		) -> PackedVector2Array:
	var native: RefCounted = NativeSim.keeping()
	if native != null:
		return native.laid_out(slots, mirrored, Vector2.RIGHT.rotated(angle), at)
	var out := PackedVector2Array()
	for i in range(slots.size()):
		var slot: Vector2 = slots[i]
		if mirrored:
			slot.x = -slot.x
		out.push_back(at + slot.rotated(angle))
	return out
