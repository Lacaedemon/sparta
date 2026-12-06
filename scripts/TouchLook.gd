class_name TouchLook
extends RefCounted
## One unit's men as SoldierTouch.mark filed the field: where they stood and their health then, the
## boxes inside which alone one of them can touch a foe body, and the foe men filed. A man's touch
## mark is read off it when SoldierPress first asks for it (SoldierTouch.touching), so it is the
## mark SoldierTouch.mark would have set, whatever has moved since; most men are never asked.

var pos := PackedVector2Array()
var hp := PackedFloat32Array()
var boxes: Array[Rect2] = []
var foes: Array = []   # the other teams' cells: {cell key -> PackedInt32Array of filed man ids}
var field_pos := PackedVector2Array()
var field_radius := PackedFloat32Array()
var radius: float = 0.0
var cell: float = 1.0


## Whether man `i`, as filed, was living and had a filed foe body within the two radii of his.
func touches(i: int) -> bool:
	if i >= pos.size() or not (i >= hp.size() or hp[i] > 0.0):
		return false
	var p: Vector2 = pos[i]
	if not TouchBoxes.near_any(p, boxes):
		return false
	var cx: int = floori(p.x / cell)
	var cy: int = floori(p.y / cell)
	for by_cell: Dictionary in foes:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var bucket: Variant = by_cell.get(((cx + dx) << 32) ^ ((cy + dy) & 0xFFFFFFFF))
				if bucket == null:
					continue
				for m: int in bucket:
					var touch: float = radius + field_radius[m]
					if field_pos[m].distance_squared_to(p) <= touch * touch:
						return true
	return false


## Drop man `i`, as a reap drops him from his unit's arrays (SoldierMelee.reap).
func remove_at(i: int) -> void:
	if i < pos.size():
		pos.remove_at(i)
	if i < hp.size():
		hp.remove_at(i)
